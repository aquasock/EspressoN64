-- SPDX-License-Identifier: GPL-3.0-or-later
-- In the place of MiSTer's RSP_core.vhd, whose ports these are: the RSP's memories and registers, for the AE350 to do its work.
-- The AE350 (ae350_rsp.v) asks for a word at a time: h_go turns when the rest stands still, h_ack follows it when h_q does.
--    h_cmd 0 DMEM, 1 IMEM (read only), 2 the RSP's registers, 3 the RDP's, 4 its PC; written with 1: BREAK
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

library mem;
use work.pFunctions.all;
use work.pRSP.all;

entity RSP_core is
   port
   (
      h_go                  : in  std_logic;
      h_we                  : in  std_logic;
      h_cmd                 : in  std_logic_vector(2 downto 0);
      h_adr                 : in  std_logic_vector(11 downto 2);
      h_dat                 : in  std_logic_vector(31 downto 0);
      h_ack                 : out std_logic := '0';
      h_q                   : out std_logic_vector(31 downto 0) := (others => '0');
      h_run                 : out std_logic := '0';                  -- the N64's CPU has started it

      clk1x                 : in  std_logic;
      ce_1x                 : in  std_logic;
      reset_1x              : in  std_logic;

      PC_trigger            : in  std_logic;
      PC_in                 : in  unsigned(11 downto 0);
      PC_out                : out unsigned(11 downto 0);
      break_out             : out std_logic := '0';

      imem_addr             : out std_logic_vector(9 downto 0) := (others => '0');
      imem_dataRead         : in  std_logic_vector(31 downto 0);

      dmem_addr             : out tDMEMarray := (others => (others => '0'));
      dmem_dataWrite        : out tDMEMarray := (others => (others => '0'));
      dmem_ReadEnable       : out std_logic;
      dmem_WriteEnable      : out std_logic_vector(15 downto 0) := (others => '0');
      dmem_dataRead         : in  tDMEMarray;

      reg_addr              : out unsigned(4 downto 0) := (others => '0');
      reg_dataWrite         : out unsigned(31 downto 0) := (others => '0');
      reg_RSP_read          : out std_logic := '0';
      reg_RDP_read          : out std_logic := '0';
      reg_RSP_write         : out std_logic := '0';
      reg_RDP_write         : out std_logic := '0';
      reg_RSP_dataRead      : in  unsigned(31 downto 0);
      reg_RDP_dataRead      : in  unsigned(31 downto 0);

      error_instr           : out std_logic := '0';
      error_stall           : out std_logic := '0';

      ss_reg_we             : in  std_logic;
      ss_vreg_we            : in  std_logic;
      ss_regs_addr          : in  unsigned(4 downto 0);
      ss_vregs_addr         : in  unsigned(2 downto 0);
      ss_regs_data          : in  std_logic_vector(31 downto 0)
   );
end entity;

architecture arch of RSP_core is
   signal go   : std_logic_vector(1 downto 0) := "00";
   signal done : std_logic := '0';
   signal n    : unsigned(1 downto 0) := "00";
begin
   PC_out <= PC_in; dmem_ReadEnable <= '0'; h_ack <= done;

   process (clk1x)
      variable w : integer range 0 to 3;
   begin
      if rising_edge(clk1x) then
         go <= go(0) & h_go; h_run <= ce_1x;
         reg_RSP_read <= '0'; reg_RSP_write <= '0'; reg_RDP_read <= '0'; reg_RDP_write <= '0'; dmem_WriteEnable <= (others => '0'); break_out <= '0';
         w := to_integer(unsigned(h_adr(3 downto 2)));
         if (n /= 0) then
            n <= n + 1;
            if (n = 2) then                                         -- a register's value stands for one clock only
               n <= "00";
               done <= not done;
               case (h_cmd) is
                  when "000"  => h_q <= dmem_dataRead(4*w) & dmem_dataRead(4*w+1) & dmem_dataRead(4*w+2) & dmem_dataRead(4*w+3);
                  when "001"  => h_q <= byteswap32(imem_dataRead);
                  when "010"  => h_q <= std_logic_vector(reg_RSP_dataRead);
                  when "011"  => h_q <= std_logic_vector(reg_RDP_dataRead);
                  when others => h_q <= ce_1x & "0000000000000000000" & std_logic_vector(PC_in);
               end case;
            end if;
         elsif (go(1) /= done) then
            n <= "01";
            for i in 0 to 15 loop
               dmem_addr(i) <= h_adr(11 downto 4);
            end loop;
            for i in 0 to 3 loop
               dmem_dataWrite(4*i) <= h_dat(31 downto 24); dmem_dataWrite(4*i+1) <= h_dat(23 downto 16); dmem_dataWrite(4*i+2) <= h_dat(15 downto 8); dmem_dataWrite(4*i+3) <= h_dat(7 downto 0);
            end loop;
            for i in 0 to 15 loop
               if (h_cmd = "000" and h_we = '1' and i / 4 = w) then dmem_WriteEnable(i) <= '1'; end if;
            end loop;
            imem_addr <= h_adr; reg_addr <= unsigned(h_adr(4 downto 2)) & "00"; reg_dataWrite <= unsigned(h_dat);
            if (h_cmd = "010") then reg_RSP_read <= not h_we; reg_RSP_write <= h_we; end if;
            if (h_cmd = "011") then reg_RDP_read <= not h_we; reg_RDP_write <= h_we; end if;
            if (h_cmd = "100") then break_out <= h_we and h_dat(0); end if;
         end if;
      end if;
   end process;
end architecture;
