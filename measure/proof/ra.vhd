library IEEE; use IEEE.std_logic_1164.all; use IEEE.numeric_std.all;
entity ra is port (value1, calcMemAddr : in unsigned(63 downto 0); privilegeMode : in unsigned(1 downto 0); bit64region : in std_logic;
 region_TLBmapped, region_cached, region_full32, region_unused : out std_logic); end entity;
architecture a of ra is signal regionTop33 : std_logic; begin
   process (value1, calcMemAddr, privilegeMode, bit64region)
   begin
   
      region_TLBmapped <= '0';
      region_cached    <= '0';
      region_full32    <= '0';
      region_unused    <= '0';
   
      if (bit64region = '1') then
         if (privilegeMode = "00") then
            if    (value1 <= x"000000ffffffffff") then region_TLBmapped <= '1';                   
            elsif (value1 <= x"3fffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"400000ffffffffff") then region_TLBmapped <= '1';                   
            elsif (value1 <= x"7fffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"80000000ffffffff") then region_cached <= '1'; region_full32 <= '1';
            elsif (value1 <= x"87ffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"88000000ffffffff") then region_cached <= '1'; region_full32 <= '1';
            elsif (value1 <= x"8fffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"90000000ffffffff") then region_full32 <= '1';                      
            elsif (value1 <= x"97ffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"98000000ffffffff") then region_cached <= '1'; region_full32 <= '1';
            elsif (value1 <= x"9fffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"a0000000ffffffff") then region_cached <= '1'; region_full32 <= '1';
            elsif (value1 <= x"a7ffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"a8000000ffffffff") then region_cached <= '1'; region_full32 <= '1';
            elsif (value1 <= x"afffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"b0000000ffffffff") then region_cached <= '1'; region_full32 <= '1';
            elsif (value1 <= x"b7ffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"b8000000ffffffff") then region_cached <= '1'; region_full32 <= '1';
            elsif (value1 <= x"bfffffffffffffff") then region_unused <= '1';                      
            elsif (value1 <= x"c00000ff7fffffff") then region_TLBmapped <= '1';                   
            elsif (value1 <= x"ffffffff7fffffff") then region_unused <= '1';                      
            elsif (value1 <= x"ffffffff9fffffff") then region_cached <= '1';                      
            elsif (value1 <= x"ffffffffbfffffff") then region_unused <= '0';                                           
            elsif (value1 <= x"ffffffffdfffffff") then region_TLBmapped <= '1';                   
            else region_TLBmapped <= '1'; 
            end if;
         elsif (privilegeMode = "01") then
            if    (value1 <= x"000000ffffffffff") then region_TLBmapped <= '1';
            elsif (value1 <= x"3fffffffffffffff") then region_unused <= '1';   
            elsif (value1 <= x"400000ffffffffff") then region_TLBmapped <= '1';
            elsif (value1 <= x"ffffffffbfffffff") then region_unused <= '1';   
            elsif (value1 <= x"ffffffffdfffffff") then region_TLBmapped <= '1';
            else region_unused <= '1';
            end if;
         elsif (privilegeMode = "10") then
            if (value1 <= x"000000FFFFFFFFFF") then region_TLBmapped <= '1'; end if;
         end if;
      else
         if (privilegeMode = "00") then
            if (calcMemAddr(31 downto 29) < 4 or calcMemAddr(31 downto 29) = 6 or calcMemAddr(31 downto 29) = 7) then region_TLBmapped <= '1'; end if;
            if (calcMemAddr(31 downto 29) = 4) then region_cached <= '1'; end if;
         elsif (privilegeMode = "01") then
            if (calcMemAddr(31 downto 29) < 4 or calcMemAddr(31 downto 29) = 6) then region_TLBmapped <= '1'; end if;
            if (calcMemAddr(31 downto 29) = 4 or calcMemAddr(31 downto 29) = 5 or calcMemAddr(31 downto 29) = 7) then region_unused <= '1'; end if;
         elsif (privilegeMode = "10") then
            if (calcMemAddr(31 downto 29) < 4) then region_TLBmapped <= '1'; end if;
            if (calcMemAddr(31 downto 29) > 3 and calcMemAddr(31 downto 29) < 8) then region_unused <= '1'; end if;
         end if;
      end if;
   end process;
end architecture;
