library IEEE;
use IEEE.std_logic_1164.all;  
use IEEE.numeric_std.all;   

library mem;
use work.pFunctions.all;
use work.pRSP.all;

entity RSP_divsqrt is
   port 
   (
      clk1x                 : in  std_logic;
      
      CalcNew               : in  std_logic;
      CalcType              : in  VECTOR_CALCTYPE;
      CalcValue             : in  std_logic_vector(15 downto 0);
      
      writebackEna          : out std_logic := '0';
      writebackData         : out std_logic_vector(15 downto 0) := (others => '0')
   );
end entity;

architecture arch of RSP_divsqrt is
         
   -- stage 3   
   signal inputData     : signed(31 downto 0);
   signal inputXOR      : signed(31 downto 0);
   signal inputAdjust   : signed(31 downto 0);
   signal clz_result    : unsigned(4 downto 0);
   signal shifted       : signed(31 downto 0);
   signal shiftedGroup  : signed(31 downto 0);
   signal groupUsed     : std_logic_vector(0 to 7);
   signal inputSmall    : std_logic;
   signal index_rom     : unsigned(9 downto 0);

   -- regs
   signal DivDP         : std_logic := '0';
   signal DivIn         : signed(15 downto 0) := (others => '0');
   signal DivOut        : signed(15 downto 0) := (others => '0');
   signal mask          : std_logic := '0';
   
   signal outshift      : integer range 0 to 31 := 0;
   
   type toutputSelect is
   (
      OUTPUT_DIVZERO,
      OUTPUT_DIVMIN,
      OUTPUT_CALC,
      OUTPUT_HI
   );
   signal outputSelect : toutputSelect;
   
   -- stage 4 
   signal div_romdata   : signed(15 downto 0);
   signal div_expand    : signed(31 downto 0); 
   signal div_shifted   : signed(31 downto 0); 
   signal div_masked    : signed(31 downto 0); 
   
   
  
begin 

 
--##############################################################
--############################### stage 3
--##############################################################
   
   inputData <= resize(signed(CalcValue), 32) when (CalcType = VCALC_VRCP or CalcType = VCALC_VSRQ or DivDP = '0') else
                DivIn & signed(CalcValue);
 
   -- EspressoN64: the same values as before in far fewer levels of logic.
   -- One is added only to numbers from -32767 to -1, whose upper 17 bits are then
   -- known, so the adder needs 15 bits and not 32.
   inputXOR <= inputData xor (0 to 31 => inputData(31));

   inputSmall <= '1' when (inputData(31 downto 15) = (31 downto 15 => '1') and inputData(14 downto 0) /= 0) else '0';
   
   inputAdjust(31 downto 15) <= inputXOR(31 downto 15);
   inputAdjust(14 downto  0) <= (not inputData(14 downto 0)) + 1 when (inputSmall = '1') else inputXOR(14 downto 0);
   
   -- Which group of four holds the first one, then the shift by whole groups, then
   -- the first one in the group that is now at the top.
   process (all)
   begin
      for i in 0 to 7 loop
         groupUsed(i) <= or inputAdjust(31 - i * 4 downto 28 - i * 4);
      end loop;
   
      clz_result(4 downto 2) <= "000";
      if    (groupUsed(0) = '1') then clz_result(4 downto 2) <= "000";
      elsif (groupUsed(1) = '1') then clz_result(4 downto 2) <= "001";
      elsif (groupUsed(2) = '1') then clz_result(4 downto 2) <= "010";
      elsif (groupUsed(3) = '1') then clz_result(4 downto 2) <= "011";
      elsif (groupUsed(4) = '1') then clz_result(4 downto 2) <= "100";
      elsif (groupUsed(5) = '1') then clz_result(4 downto 2) <= "101";
      elsif (groupUsed(6) = '1') then clz_result(4 downto 2) <= "110";
      elsif (groupUsed(7) = '1') then clz_result(4 downto 2) <= "111";
      end if;
   
      case (clz_result(4 downto 2)) is
         when "000"  => shiftedGroup <= inputAdjust;
         when "001"  => shiftedGroup <= inputAdjust(27 downto 0) &  4x"0";
         when "010"  => shiftedGroup <= inputAdjust(23 downto 0) &  8x"0";
         when "011"  => shiftedGroup <= inputAdjust(19 downto 0) & 12x"0";
         when "100"  => shiftedGroup <= inputAdjust(15 downto 0) & 16x"0";
         when "101"  => shiftedGroup <= inputAdjust(11 downto 0) & 20x"0";
         when "110"  => shiftedGroup <= inputAdjust( 7 downto 0) & 24x"0";
         when others => shiftedGroup <= inputAdjust( 3 downto 0) & 28x"0";
      end case;
   
      if    (shiftedGroup(31) = '1') then clz_result(1 downto 0) <= "00";
      elsif (shiftedGroup(30) = '1') then clz_result(1 downto 0) <= "01";
      elsif (shiftedGroup(29) = '1') then clz_result(1 downto 0) <= "10";
      elsif (shiftedGroup(28) = '1') then clz_result(1 downto 0) <= "11";
      else                                clz_result(1 downto 0) <= "00";
      end if;
   
      case (clz_result(1 downto 0)) is
         when "00"   => shifted <= shiftedGroup;
         when "01"   => shifted <= shiftedGroup(30 downto 0) & "0";
         when "10"   => shifted <= shiftedGroup(29 downto 0) & "00";
         when others => shifted <= shiftedGroup(28 downto 0) & "000";
      end case;
   end process;
   
   index_rom <= '1' & (not clz_result(0)) & unsigned(shifted(30 downto 23)) when (CalcType = VCALC_VSRQ or CalcType = VCALC_VSRQL) else
                '0' & unsigned(shifted(30 downto 22));
   
   process (clk1x)
   begin
      if (rising_edge(clk1x)) then
      
         writebackEna   <= '0';
         mask           <= inputData(31);
         
         if (CalcType = VCALC_VRCP or CalcType = VCALC_VRCPL) then
            outshift    <= 31 - to_integer(clz_result);
         else
            outshift    <= (31 - to_integer(clz_result)) / 2;
         end if;
      
         if (CalcNew = '1') then
         
            case (CalcType) is
         
               when VCALC_VRCP | VCALC_VRCPL | VCALC_VSRQ | VCALC_VSRQL =>
                  writebackEna     <= '1';
                  DivDP            <= '0';
                  if (inputAdjust = 0) then
                     outputSelect <= OUTPUT_DIVZERO;
                  elsif (inputData = -32768) then
                     outputSelect <= OUTPUT_DIVMIN;
                  else
                     outputSelect <= OUTPUT_CALC;
                  end if;

               when VCALC_VRCPH | VCALC_VRSQH =>
                  writebackEna     <= '1';
                  DivDP            <= '1';
                  DivIn            <= signed(CalcValue);
                  outputSelect     <= OUTPUT_HI;

               when others => null;
         
            end case;
         
         end if;
         
      end if; -- clock
   end process;
   
   iRSP_divtable : entity work.RSP_divtable
   port map
   (
      clk1x     => clk1x,
      address   => index_rom,
      data      => div_romdata
   );

--##############################################################
--############################### stage 4
--##############################################################
   
   div_expand  <= "01" & div_romdata & 14x"0";
   div_shifted <= shift_right(div_expand, outshift);
   div_masked  <= div_shifted xor (0 to 31 => mask);
   
   process (all)
   begin
      
      case (outputSelect) is
      
         when OUTPUT_DIVZERO => 
            writebackData <= x"FFFF";
         
         when OUTPUT_DIVMIN  => writebackData <= (others => '0');
            writebackData <= x"0000";
         
         when OUTPUT_CALC =>
            writebackData <= std_logic_vector(div_masked(15 downto 0));
            
         when OUTPUT_HI =>
            writebackData <= std_logic_vector(DivOut);
            
      end case; 
      
   end process;
   
   process (clk1x)
   begin
      if (rising_edge(clk1x)) then
      
         if (writebackEna = '1') then
      
            case (outputSelect) is
            
               when OUTPUT_DIVZERO => 
                  DivOut        <= x"7FFF";
               
               when OUTPUT_DIVMIN  =>
                  DivOut        <= x"FFFF";
               
               when OUTPUT_CALC =>
                  DivOut <= div_masked(31 downto 16);
   
               when others => null;
   
            end case; 
            
         end if;
         
      end if; -- clock
   end process;
   
   
   

end architecture;





