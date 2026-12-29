-- SPDX-License-Identifier: GPL-3.0-or-later
-- Reads the framebuffer for lines that are not drawn yet: colour and depth in blocks of 32
-- bytes, and of each block the ninth bits, a word of 32 bits. Up to eight lines wait here;
-- a block is asked for on each clock and none waits for the one before it.
-- The line memories are a ring of 256 blocks; a line's first block is given with it.
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity RDP_fetch is
   port
   (
      clk1x     : in  std_logic;
      reset     : in  std_logic;
      -- a line
      req       : in  std_logic;
      addrC     : in  unsigned(25 downto 0);
      addrZ     : in  unsigned(25 downto 0);
      sizeM1    : in  unsigned(11 downto 0);
      sizeShift : in  integer range 0 to 2;           -- bytes a pixel: 1, 2, 4
      unitno    : in  unsigned(7 downto 0);
      readC, readZ, nineC, nineZ : in  std_logic;
      texture   : in  std_logic;                      -- instead: a texture's blocks, addrC's to texLast
      texLast   : in  unsigned(17 downto 0);
      done      : out std_logic := '0';               -- a line's blocks are there, in order
      done9     : out std_logic := '0';               -- a line's ninth bits are
      -- blocks from the RDRAM
      fb_room   : in  std_logic;
      fb_put    : out std_logic := '0';
      fb_adr    : out std_logic_vector(17 downto 0) := (others => '0');
      fb_have   : in  std_logic;
      fb_data   : in  std_logic_vector(255 downto 0);
      fb_take   : out std_logic := '0';
      -- runs of ninth-bit words
      n9_room   : in  std_logic;
      n9_put    : out std_logic := '0';
      n9_adr    : out std_logic_vector(17 downto 0) := (others => '0');
      n9_count  : out std_logic_vector(7 downto 0) := (others => '0');   -- less one
      n9_have   : in  std_logic;
      n9_data   : in  std_logic_vector(31 downto 0);
      -- to the line memories
      ram_adr   : out std_logic_vector(8 downto 0) := (others => '0');
      ram_data  : out std_logic_vector(127 downto 0) := (others => '0');
      ram_weT   : out std_logic := '0';
      ram_weC, ram_weZ : out std_logic := '0';
      ram9_adr  : out std_logic_vector(7 downto 0) := (others => '0');
      ram9_data : out std_logic_vector(31 downto 0) := (others => '0');
      ram9_weC, ram9_weZ : out std_logic := '0'
   );
end entity;

architecture arch of RDP_fetch is
   type tline is record
      cf, cl, zf, zl : unsigned(17 downto 0);
      u              : unsigned(7 downto 0);
      rc, rz, nc, nz, tx : std_logic;
   end record;
   type tlines is array(0 to 7) of std_logic_vector(84 downto 0);
   function pack(l : tline) return std_logic_vector is
   begin
      return l.tx & l.nz & l.nc & l.rz & l.rc & std_logic_vector(l.u) & std_logic_vector(l.zl) & std_logic_vector(l.zf) & std_logic_vector(l.cl) & std_logic_vector(l.cf);
   end function;
   function unpack(r : std_logic_vector(84 downto 0)) return tline is
      variable l : tline;
   begin
      l.cf := unsigned(r(17 downto 0)); l.cl := unsigned(r(35 downto 18)); l.zf := unsigned(r(53 downto 36)); l.zl := unsigned(r(71 downto 54)); l.u := unsigned(r(79 downto 72));
      l.rc := r(80); l.rz := r(81); l.nc := r(82); l.nz := r(83); l.tx := r(84);
      return l;
   end function;
   signal q  : tlines;
   signal wp, ap, bp : unsigned(3 downto 0) := (others => '0');

   signal ae : tline;
   signal a_busy, a_z : std_logic := '0';
   signal a_cur : unsigned(17 downto 0) := (others => '0');
   signal a_u   : unsigned(7 downto 0) := (others => '0');
   -- what each block asked for is: empty, depth, last of its line, where it goes
   type ttags is array(0 to 15) of std_logic_vector(11 downto 0);
   signal t : ttags;
   signal tw, tr : unsigned(5 downto 0) := (others => '0');
   signal beat, take : std_logic := '0';

   signal be : tline;
   signal b_busy, b_z : std_logic := '0';
   type ttags9 is array(0 to 15) of std_logic_vector(17 downto 0);
   signal n : ttags9;
   signal nw, nr : unsigned(4 downto 0) := (others => '0');
   signal nk : unsigned(7 downto 0) := (others => '0');
begin
   fb_take <= take;
   process (clk1x)
      variable e    : tline;
      variable lb   : unsigned(25 downto 0);
      variable h    : std_logic_vector(11 downto 0);
      variable h9   : std_logic_vector(17 downto 0);
      variable last : std_logic;
      variable len  : unsigned(17 downto 0);
   begin
      if rising_edge(clk1x) then
         done <= '0'; done9 <= '0'; fb_put <= '0'; n9_put <= '0'; take <= '0';
         ram_weC <= '0'; ram_weZ <= '0'; ram_weT <= '0'; ram9_weC <= '0'; ram9_weZ <= '0';

         if (req = '1') then
            lb := addrC + shift_left(resize(sizeM1, 26), sizeShift) + shift_left(to_unsigned(1, 26), sizeShift) - 1;
            e.cf := addrC(22 downto 5); e.cl := lb(22 downto 5);
            lb := addrZ + (resize(sizeM1, 25) & '1');
            e.zf := addrZ(22 downto 5); e.zl := lb(22 downto 5);
            e.u := unitno; e.rc := readC; e.rz := readZ; e.nc := nineC; e.nz := nineZ; e.tx := texture;
            if (texture = '1') then e.cl := texLast; e.rc := '1'; e.rz := '0'; e.nc := '0'; e.nz := '0'; end if;
            q(to_integer(wp(2 downto 0))) <= pack(e); wp <= wp + 1;
         end if;

         -- ask for blocks
         if (a_busy = '0') then
            if (ap /= wp) then
               e := unpack(q(to_integer(ap(2 downto 0)))); ae <= e; ap <= ap + 1;
               a_busy <= '1'; a_z <= not e.rc; a_u <= e.u;
               if (e.rc = '1') then a_cur <= e.cf; else a_cur <= e.zf; end if;
            end if;
         elsif (fb_room = '1' and tw - tr < 14) then
            if (ae.rc = '0' and ae.rz = '0') then
               t(to_integer(tw(3 downto 0))) <= "0101" & "00000000"; tw <= tw + 1; a_busy <= '0';
            else
               last := '0';
               a_cur <= a_cur + 1; a_u <= a_u + 1;
               if (a_z = '0' and a_cur = ae.cl) then
                  if (ae.rz = '1') then a_z <= '1'; a_cur <= ae.zf; a_u <= ae.u; else last := '1'; end if;
               elsif (a_z = '1' and a_cur = ae.zl) then last := '1'; end if;
               if (last = '1') then a_busy <= '0'; end if;
               fb_put <= '1'; fb_adr <= std_logic_vector(a_cur);
               t(to_integer(tw(3 downto 0))) <= ae.tx & '0' & a_z & last & std_logic_vector(a_u); tw <= tw + 1;
            end if;
         end if;

         -- and put them away, two halves each
         h := t(to_integer(tr(3 downto 0)));
         if (tr /= tw) then
            if (h(10) = '1') then done <= '1'; tr <= tr + 1;
            elsif (fb_have = '1' and take = '0') then
               ram_adr <= h(7 downto 0) & beat;
               if (beat = '0') then ram_data <= fb_data(127 downto 0); else ram_data <= fb_data(255 downto 128); end if;
               ram_weC <= not h(9) and not h(11); ram_weZ <= h(9); ram_weT <= h(11);
               beat <= not beat;
               if (beat = '1') then take <= '1'; tr <= tr + 1; done <= h(8); end if;
            end if;
         end if;

         -- the ninth bits: a run for the colour's, one for the depth's
         if (b_busy = '0') then
            if (bp /= wp) then
               e := unpack(q(to_integer(bp(2 downto 0)))); be <= e; bp <= bp + 1;
               b_busy <= '1'; b_z <= not e.nc;
            end if;
         elsif (n9_room = '1' and nw - nr < 14) then
            if (be.nc = '0' and be.nz = '0') then
               n(to_integer(nw(3 downto 0))) <= "10" & x"0000"; nw <= nw + 1; b_busy <= '0';
            else
               if (b_z = '0') then n9_adr <= std_logic_vector(be.cf); len := be.cl - be.cf; else n9_adr <= std_logic_vector(be.zf); len := be.zl - be.zf; end if;
               n9_put <= '1'; n9_count <= std_logic_vector(len(7 downto 0));
               last := b_z or not be.nz;
               n(to_integer(nw(3 downto 0))) <= '0' & (b_z & std_logic_vector(be.u) & std_logic_vector(len(6 downto 0)) & last); nw <= nw + 1;
               if (last = '1') then b_busy <= '0'; else b_z <= '1'; end if;
            end if;
         end if;
         h9 := n(to_integer(nr(3 downto 0)));
         if (nr /= nw) then
            if (h9(17) = '1') then done9 <= '1'; nr <= nr + 1;
            elsif (n9_have = '1') then
               ram9_adr <= std_logic_vector(unsigned(h9(15 downto 8)) + nk); ram9_data <= n9_data;
               ram9_weC <= not h9(16); ram9_weZ <= h9(16);
               nk <= nk + 1;
               if (nk = unsigned('0' & h9(7 downto 1))) then nk <= (others => '0'); nr <= nr + 1; done9 <= h9(0); end if;
            end if;
         end if;

         if (reset = '1') then
            wp <= (others => '0'); ap <= (others => '0'); bp <= (others => '0'); a_busy <= '0'; b_busy <= '0';
            tw <= (others => '0'); tr <= (others => '0'); nw <= (others => '0'); nr <= (others => '0'); beat <= '0'; nk <= (others => '0');
         end if;
      end if;
   end process;
end architecture;
