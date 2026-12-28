library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

LIBRARY altera_mf;
USE altera_mf.altera_mf_components.all;

entity Shiftreg is
   generic
   (
      USE_BRAM    : std_logic;
      DEPTH       : natural;
      BITS        : natural
   );
   port
   (
      clk         : in std_logic;
      clk_en      : in std_logic;
      data_in     : in std_logic_vector(BITS-1 downto 0);
      data_out    : out std_logic_vector(BITS-1 downto 0)
   );
end entity;

architecture arch of Shiftreg is
 type t is array(0 to DEPTH-1) of std_logic_vector(BITS-1 downto 0); signal m : t;
begin
 process(clk) begin if rising_edge(clk) then if clk_en='1' then m <= data_in & m(0 to DEPTH-2); end if; end if; end process;
 data_out <= m(DEPTH-1);
end architecture;