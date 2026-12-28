library IEEE;
use IEEE.std_logic_1164.all;  
use IEEE.numeric_std.all;   

-- EspressoN64: 64x64 bits from six 27x36 multipliers of the GW5AST, in two clocks
-- and not one. Every user leaves that much time: the FPU reads the result three
-- clocks after the operands are set, hi and lo take it later still.
entity cpu_mul is
   port 
   (
      clk       : in  std_logic;
      sign      : in  std_logic;
      value1_in : in  std_logic_vector(63 downto 0);        
      value2_in : in  std_logic_vector(63 downto 0);      
      result    : out std_logic_vector(127 downto 0)
   );
end entity;

architecture arch of cpu_mul is
   signal a0, a1, a2 : signed(26 downto 0);
   signal b0, b1     : signed(34 downto 0);
   signal p00, p01, p10, p11, p20, p21 : signed(61 downto 0) := (others => '0');
begin 
   a0 <= signed('0' & value1_in(25 downto  0));
   a1 <= signed('0' & value1_in(51 downto 26));
   a2 <= resize(signed((sign and value1_in(63)) & value1_in(63 downto 52)), 27);
   b0 <= signed('0' & value2_in(33 downto  0));
   b1 <= resize(signed((sign and value2_in(63)) & value2_in(63 downto 34)), 35);

   process (clk)
   begin
      if rising_edge(clk) then
         p00 <= a0 * b0;
         p01 <= a0 * b1;
         p10 <= a1 * b0;
         p11 <= a1 * b1;
         p20 <= a2 * b0;
         p21 <= a2 * b1;
         result <= std_logic_vector(resize(p00, 128) + shift_left(resize(p01, 128), 34)
                 + shift_left(resize(p10, 128), 26) + shift_left(resize(p11, 128), 60)
                 + shift_left(resize(p20, 128), 52) + shift_left(resize(p21, 128), 86));
      end if;
   end process;
end architecture;
