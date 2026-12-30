-- SPDX-License-Identifier: GPL-3.0-or-later
-- The ports of MiSTer's CPU (cpu.vhd, GPL-3.0, Robert Peip), with cpu.v behind them, through cpu_port.v.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpu_tang is
   port
   (
      clk1x                 : in  std_logic;
      clk93                 : in  std_logic;
      clk2x                 : in  std_logic;
      ce_1x                 : in  std_logic;
      ce_93                 : in  std_logic;
      reset_1x              : in  std_logic;
      reset_93              : in  std_logic;
      preNMI                : in  std_logic;
      INSTRCACHEON          : in  std_logic;
      DATACACHEON           : in  std_logic;
      DATACACHESLOW         : in  std_logic_vector(3 downto 0); 
      DATACACHEFORCEWEB     : in  std_logic;
      DATACACHETLBON        : in  std_logic;
      RANDOMMISS            : in  unsigned(3 downto 0);
      DISABLE_BOOTCOUNT     : in  std_logic;
      DISABLE_DTLBMINI      : in  std_logic;
      irqRequest            : in  std_logic;
      irqCartRequest        : in  std_logic;
      cpuPaused             : in  std_logic;
      error_instr           : out std_logic := '0';
      error_stall           : out std_logic := '0';
      error_FPU             : out std_logic := '0';
      error_exception       : out std_logic := '0';
      error_fifo            : out std_logic := '0';
      error_TLB             : out std_logic := '0';
      mem_request           : out std_logic := '0';
      mem_rnw               : out std_logic := '0'; 
      mem_address           : buffer unsigned(31 downto 0) := (others => '0'); 
      mem_req64             : out std_logic := '0'; 
      mem_size              : out unsigned(2 downto 0) := (others => '0');
      mem_writeMask         : out std_logic_vector(7 downto 0) := (others => '0'); 
      mem_dataWrite         : out std_logic_vector(63 downto 0) := (others => '0');
      mem_dataRead          : in  std_logic_vector(63 downto 0); 
      mem_done              : in  std_logic;
      rdram_granted2x       : in  std_logic;
      rdram_done            : in  std_logic;
      ddr3_DOUT             : in  std_logic_vector(63 downto 0);
      ddr3_DOUT_READY       : in  std_logic;
      ram_done              : in  std_logic;
      ram_rnw               : in  std_logic;
      ram_dataRead          : in  std_logic_vector(31 downto 0); 
      SS_reset              : in  std_logic;
      loading_savestate     : in  std_logic;
      SS_DataWrite          : in  std_logic_vector(63 downto 0);
      SS_Adr                : in  unsigned(11 downto 0);
      SS_wren_CPU           : in  std_logic;
      SS_rden_CPU           : in  std_logic;
      SS_DataRead_CPU       : out std_logic_vector(63 downto 0);
      SS_idle               : out std_logic;

      -- its lines, on u_clk, and the notices: n64_mem.v
      u_clk                 : in  std_logic;
      u_rst                 : in  std_logic;
      u_have                : out std_logic;
      u_we                  : out std_logic;
      u_adr                 : out std_logic_vector(24 downto 0);
      u_dat                 : out std_logic_vector(255 downto 0);
      u_msk                 : out std_logic_vector(31 downto 0);
      u_take                : in  std_logic;
      u_got                 : in  std_logic;
      u_q                   : in  std_logic_vector(255 downto 0);
      fence                 : out std_logic;
      nt_room               : out std_logic;
      nt_put                : in  std_logic;
      nt_d                  : in  std_logic_vector(19 downto 0)
   );
end entity;

architecture arch of cpu_tang is
   component cpu_port is
      port (clk1x, clk93, rst, irq, irq_cart, nmi : in std_logic;
         mem_request, mem_rnw : out std_logic; mem_address : out std_logic_vector(31 downto 0); mem_writemask : out std_logic_vector(3 downto 0);
         mem_datawrite : out std_logic_vector(31 downto 0); mem_dataread : in std_logic_vector(31 downto 0); mem_done : in std_logic;
         u_clk, u_rst : in std_logic; u_have, u_we : out std_logic; u_adr : out std_logic_vector(24 downto 0); u_dat : out std_logic_vector(255 downto 0);
         u_msk : out std_logic_vector(31 downto 0); u_take, u_got : in std_logic; u_q : in std_logic_vector(255 downto 0);
         fence, nt_room : out std_logic; nt_put : in std_logic; nt_d : in std_logic_vector(19 downto 0));
   end component;
   signal adr : std_logic_vector(31 downto 0);
begin
   mem_address <= unsigned(adr);
   mem_size    <= "001";
   mem_req64   <= '0';
   mem_writeMask(7 downto 4)   <= "0000";
   mem_dataWrite(63 downto 32) <= (others => '0');
   SS_DataRead_CPU <= (others => '0');
   SS_idle     <= '1';
   iport : cpu_port
   port map (clk1x => clk1x, clk93 => clk93, rst => reset_93, irq => irqRequest, irq_cart => irqCartRequest, nmi => preNMI,
      mem_request => mem_request, mem_rnw => mem_rnw, mem_address => adr, mem_writemask => mem_writeMask(3 downto 0),
      mem_datawrite => mem_dataWrite(31 downto 0), mem_dataread => mem_dataRead(31 downto 0), mem_done => mem_done,
      u_clk => u_clk, u_rst => u_rst, u_have => u_have, u_we => u_we, u_adr => u_adr, u_dat => u_dat, u_msk => u_msk, u_take => u_take, u_got => u_got, u_q => u_q,
      fence => fence, nt_room => nt_room, nt_put => nt_put, nt_d => nt_d);
end architecture;
