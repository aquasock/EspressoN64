library IEEE; use IEEE.std_logic_1164.all; use IEEE.numeric_std.all;
entity rb is port (value1, calcMemAddr : in unsigned(63 downto 0); privilegeMode : in unsigned(1 downto 0); bit64region : in std_logic;
 region_TLBmapped, region_cached, region_full32, region_unused : out std_logic); end entity;
architecture a of rb is signal regionTop33 : std_logic; begin
   regionTop33 <= '1' when (value1(63 downto 31) = (63 downto 31 => '1')) else '0';

   process (all)
   begin
   
      region_TLBmapped <= '0';
      region_cached    <= '0';
      region_full32    <= '0';
      region_unused    <= '0';
   
      if (bit64region = '1') then
         if (privilegeMode = "00") then
            -- EspressoN64: the ends of the regions told from the upper bits, without comparators
            case (value1(63 downto 62)) is
               when "00" | "01" =>
                  if (value1(61 downto 40) = 0) then region_TLBmapped <= '1'; else region_unused <= '1'; end if;
               when "10" =>
                  if (value1(58 downto 32) = 0) then
                     region_full32 <= '1';
                     if (value1(61 downto 59) /= 2) then region_cached <= '1'; end if;
                  else
                     region_unused <= '1';
                  end if;
               when others =>
                  if (regionTop33 = '1') then
                     if (value1(30) = '1') then region_TLBmapped <= '1'; elsif (value1(29) = '0') then region_cached <= '1'; end if;
                  elsif (value1(61 downto 40) = 0 and (value1(39 downto 32) /= 255 or value1(31) = '0')) then
                     region_TLBmapped <= '1';
                  else
                     region_unused <= '1';
                  end if;
            end case;
         elsif (privilegeMode = "01") then
            if (value1(63) = '0' and value1(61 downto 40) = 0) then
               region_TLBmapped <= '1';
            elsif (regionTop33 = '1' and value1(30 downto 29) = 2) then
               region_TLBmapped <= '1';
            else
               region_unused <= '1';
            end if;
         elsif (privilegeMode = "10") then
            if (value1(63 downto 40) = 0) then region_TLBmapped <= '1'; end if;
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
