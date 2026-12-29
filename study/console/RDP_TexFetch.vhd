library IEEE;
use IEEE.std_logic_1164.all;  
use IEEE.numeric_std.all; 

use work.pRDP.all;

entity RDP_TexFetch is
   port 
   (
      clk1x                : in  std_logic;
      trigger              : in  std_logic;
      step2                : in  std_logic;
      mode2                : in  std_logic;
      
      DISABLEFILTER        : in  std_logic;
         
      error_texMode        : out std_logic;       
         
      settings_otherModes  : in  tsettings_otherModes;
      settings_Convert     : in  tsettings_Convert;
      settings_tile        : in  tsettings_tile;
      index_S              : in  unsigned(9 downto 0);
      index_S1             : in  unsigned(9 downto 0);
      index_S2             : in  unsigned(9 downto 0);
      index_S3             : in  unsigned(9 downto 0);
      index_SN             : in  unsigned(9 downto 0);
      index_T              : in  unsigned(9 downto 0);
      index_TN             : in  unsigned(9 downto 0);
      
      frac_S               : in  unsigned(4 downto 0);
      frac_T               : in  unsigned(4 downto 0);
            
      tex_addr             : out tTextureRamAddr;
      tex_data_in          : in  tTextureRamData;
      PaletteAddr          : out tPaletteRamAddr;
      PaletteRamData       : in  tPaletteRamData;
      
      -- synthesis translate_off
      export_TextureAddr   : out tcolor4_u12;
      export_TexFt_addr    : out tcolor4_u32;
      export_TexFt_data    : out tcolor4_u32;
      export_TexFt_db1     : out tcolor4_u32;
      export_TexFt_db3     : out tcolor4_u32;
      export_TexFt_mode    : out unsigned(1 downto 0);
      export2_TexFt_addr   : out tcolor4_u32;
      export2_TexFt_data   : out tcolor4_u32;
      export2_TexFt_db1    : out tcolor4_u32;
      export2_TexFt_db3    : out tcolor4_u32;
      export2_TexFt_mode   : out unsigned(1 downto 0);
      -- synthesis translate_on
      
      tex_color_out        : out tcolor3_u9 := (others  => (others => '0'));
      tex_alpha_out        : out unsigned(7 downto 0) := (others => '0');
      tex2_color_out       : out tcolor3_u9 := (others  => (others => '0'));
      tex2_alpha_out       : out unsigned(7 downto 0) := (others => '0');
      tex_copy             : out unsigned(63 downto 0) := (others => '0')
   );
end entity;

architecture arch of RDP_TexFetch is

   -- address calculation
   signal d_addr_base, d_addr_baseN : unsigned(11 downto 0);
   signal q_addr_base              : unsigned(11 downto 0);
   signal q_addr_baseN             : unsigned(11 downto 0);
               
   signal addr_calcS0            : unsigned(12 downto 0);
   signal addr_calcS1            : unsigned(12 downto 0);
   signal addr_calcS2            : unsigned(12 downto 0);
   signal addr_calcS3            : unsigned(12 downto 0);
               
   signal addr_calcT0            : unsigned(12 downto 0);
   signal addr_calcT1            : unsigned(12 downto 0);
   signal addr_calcT2            : unsigned(12 downto 0);
   signal addr_calcT3            : unsigned(12 downto 0);
               
   signal addr_calcR0            : unsigned(12 downto 0);
   signal addr_calcR1            : unsigned(12 downto 0);
   signal addr_calcR2            : unsigned(12 downto 0);
   signal addr_calcR3            : unsigned(12 downto 0);

   -- first cycle   
   signal settings_tile_1        : tsettings_tile; 
   signal settings_tile0_1       : tsettings_tile := SETTINGSTILEINIT; 
   signal settings_tile1_1       : tsettings_tile := SETTINGSTILEINIT; 
   signal tex_data_1             : tTextureRamData := (others => (others => '0'));   
   signal tex_data               : tTextureRamData;      
   signal pal_data_1             : tPaletteRamData := (others => (others => '0'));   
   signal pal_data               : tPaletteRamData;   
   
   signal frac_S_1               : unsigned(4 downto 0);
   signal frac_T_1               : unsigned(4 downto 0);   
   signal frac_S_1_s1            : unsigned(4 downto 0) := (others => '0');
   signal frac_T_1_s1            : unsigned(4 downto 0) := (others => '0');   
   signal frac_S_1_s2            : unsigned(4 downto 0) := (others => '0');
   signal frac_T_1_s2            : unsigned(4 downto 0) := (others => '0');
   
   signal select0next            : unsigned(2 downto 0);
   signal select1next            : unsigned(2 downto 0);
   signal select2next            : unsigned(2 downto 0);
   signal select3next            : unsigned(2 downto 0);
   signal select0                : integer range 0 to 7;
   signal select1                : integer range 0 to 7;
   signal select2                : integer range 0 to 7;
   signal select3                : integer range 0 to 7;
   signal select0_s1             : integer range 0 to 7 := 0;
   signal select1_s1             : integer range 0 to 7 := 0;
   signal select2_s1             : integer range 0 to 7 := 0;
   signal select3_s1             : integer range 0 to 7 := 0;
   signal select0_s2             : integer range 0 to 7 := 0;
   signal select1_s2             : integer range 0 to 7 := 0;
   signal select2_s2             : integer range 0 to 7 := 0;
   signal select3_s2             : integer range 0 to 7 := 0;
                                 
   signal pal4Index0Next         : unsigned(1 downto 0);
   signal pal4Index1Next         : unsigned(1 downto 0);
   signal pal4Index2Next         : unsigned(1 downto 0);
   signal pal4Index3Next         : unsigned(1 downto 0);
   signal pal8Index0Next         : std_logic;
   signal pal8Index1Next         : std_logic;
   signal pal8Index2Next         : std_logic;
   signal pal8Index3Next         : std_logic;
                                 
   signal pal4Index0             : unsigned(1 downto 0);
   signal pal4Index1             : unsigned(1 downto 0);
   signal pal4Index2             : unsigned(1 downto 0);
   signal pal4Index3             : unsigned(1 downto 0);
   signal pal8Index0             : std_logic;
   signal pal8Index1             : std_logic;
   signal pal8Index2             : std_logic;
   signal pal8Index3             : std_logic;
   signal pal4Index0_s1          : unsigned(1 downto 0) := (others => '0');
   signal pal4Index1_s1          : unsigned(1 downto 0) := (others => '0');
   signal pal4Index2_s1          : unsigned(1 downto 0) := (others => '0');
   signal pal4Index3_s1          : unsigned(1 downto 0) := (others => '0');
   signal pal8Index0_s1          : std_logic := '0';
   signal pal8Index1_s1          : std_logic := '0';
   signal pal8Index2_s1          : std_logic := '0';
   signal pal8Index3_s1          : std_logic := '0';
   signal pal4Index0_s2          : unsigned(1 downto 0) := (others => '0');
   signal pal4Index1_s2          : unsigned(1 downto 0) := (others => '0');
   signal pal4Index2_s2          : unsigned(1 downto 0) := (others => '0');
   signal pal4Index3_s2          : unsigned(1 downto 0) := (others => '0');
   signal pal8Index0_s2          : std_logic := '0';
   signal pal8Index1_s2          : std_logic := '0';
   signal pal8Index2_s2          : std_logic := '0';
   signal pal8Index3_s2          : std_logic := '0';
   
   signal tex_in0                : unsigned(15 downto 0);
   signal tex_in1                : unsigned(15 downto 0);
   signal tex_in2                : unsigned(15 downto 0);
   signal tex_in3                : unsigned(15 downto 0);
   signal tex_in4                : unsigned(15 downto 0);
   signal tex_in5                : unsigned(15 downto 0);
   signal tex_in6                : unsigned(15 downto 0);
   signal tex_in7                : unsigned(15 downto 0);
   
   signal tex4_0                 : unsigned(3 downto 0);
   signal tex4_1                 : unsigned(3 downto 0);
   signal tex4_2                 : unsigned(3 downto 0);
   signal tex4_3                 : unsigned(3 downto 0);
   
   signal tex8_0                 : unsigned(7 downto 0);
   signal tex8_1                 : unsigned(7 downto 0);
   signal tex8_2                 : unsigned(7 downto 0);
   signal tex8_3                 : unsigned(7 downto 0);
   
   signal texY                   : unsigned(7 downto 0);
  
   -- synthesis translate_off
   signal addr_base_1            : unsigned(11 downto 0);
   signal addr_base_1N           : unsigned(11 downto 0);   
   signal addr_base1_1           : unsigned(11 downto 0) := (others => '0');
   signal addr_base1_1N          : unsigned(11 downto 0) := (others => '0');   
   signal addr_base2_1           : unsigned(11 downto 0) := (others => '0');
   signal addr_base2_1N          : unsigned(11 downto 0) := (others => '0');
   -- synthesis translate_on
  
   -- second cycle
   signal settings_tile_2        : tsettings_tile;
   signal settings_tile0_2       : tsettings_tile := SETTINGSTILEINIT;
   signal settings_tile1_2       : tsettings_tile := SETTINGSTILEINIT;
   
   signal frac_S_2_calc          : signed(5 downto 0);
   signal frac_T_2_calc          : signed(5 downto 0);
   signal frac_S_2               : signed(5 downto 0);
   signal frac_T_2               : signed(5 downto 0);
   signal frac_S_2_s1            : signed(5 downto 0) := (others => '0');
   signal frac_T_2_s1            : signed(5 downto 0) := (others => '0');
   signal frac_S_2_s2            : signed(5 downto 0) := (others => '0');
   signal frac_T_2_s2            : signed(5 downto 0) := (others => '0');
   
   signal texmode_calc           : unsigned(1 downto 0);
   signal texmode                : unsigned(1 downto 0);
   signal texmode_s1             : unsigned(1 downto 0) := (others => '0');
   signal texmode_s2             : unsigned(1 downto 0) := (others => '0');
   
   signal tex_color_read         : tcolor3_u8 := (others => (others => '0'));
   signal tex_alpha_read         : unsigned(7 downto 0) := (others => '0');
   
   signal tex_copy_read          : unsigned(63 downto 0) := (others => '0');
   
   signal tex_color              : tcolor44_u9;
   
   signal filter_sub1_a          : tcolor4_u9;
   signal filter_sub1_b          : tcolor4_u9;
   signal filter_sub2_a          : tcolor4_u9;
   signal filter_sub2_b          : tcolor4_u9;
   
   type tfilter_sub is array(0 to 3) of signed(9 downto 0);
   signal filter_sub1            : tfilter_sub;
   signal filter_sub2            : tfilter_sub;
   
   type tfilter_mul is array(0 to 3) of signed(15 downto 0);
   signal filter_mul1            : tfilter_mul;
   signal filter_mul2            : tfilter_mul;
   signal filter_sum1            : tfilter_mul;
   
   type tfilter_sum is array(0 to 3) of signed(10 downto 0);
   signal filter_sum2            : tfilter_sum;
   
   signal tex_color_select       : tcolor3_u9;
   signal tex_alpha_select       : unsigned(7 downto 0);
      
   signal tex_color_next2        : tcolor3_u9;
   signal tex_alpha_next2        : unsigned(7 downto 0);
   
   signal tex_color_outnext      : tcolor3_u9 := (others  => (others => '0'));
   signal tex_alpha_outnext      : unsigned(7 downto 0) := (others => '0');
   signal tex2_color_outnext     : tcolor3_u9 := (others  => (others => '0'));
   signal tex2_alpha_outnext     : unsigned(7 downto 0) := (others => '0');
   
   signal tex_color_outnext2     : tcolor3_u9 := (others  => (others => '0'));
   signal tex_alpha_outnext2     : unsigned(7 downto 0) := (others => '0');
   signal tex2_color_outnext2    : tcolor3_u9 := (others  => (others => '0'));
   signal tex2_alpha_outnext2    : unsigned(7 downto 0) := (others => '0');
   
   -- synthesis translate_off
   signal exportNext_TexFt_addr  : tcolor4_u32;
   signal exportNext_TexFt_data  : tcolor4_u32;
   signal exportNext_TexFt_db1   : tcolor4_u32;
   signal exportNext_TexFt_db3   : tcolor4_u32;
   -- synthesis translate_on
  
   signal q_index_S, a1_index_S, a2_index_S : unsigned(9 downto 0);
   signal q_index_S1, a1_index_S1, a2_index_S1 : unsigned(9 downto 0);
   signal q_index_S2, a1_index_S2, a2_index_S2 : unsigned(9 downto 0);
   signal q_index_S3, a1_index_S3, a2_index_S3 : unsigned(9 downto 0);
   signal q_index_SN, a1_index_SN, a2_index_SN : unsigned(9 downto 0);
   signal q_index_T, a1_index_T, a2_index_T : unsigned(9 downto 0);
   signal q_index_TN, a1_index_TN, a2_index_TN : unsigned(9 downto 0);
   signal q_frac_S, a1_frac_S, a2_frac_S : unsigned(4 downto 0);
   signal q_frac_T, a1_frac_T, a2_frac_T : unsigned(4 downto 0);
   signal q_settings_tile, a1_settings_tile, a2_settings_tile : tsettings_tile;
   signal a1_addr_base, a2_addr_base, a1_addr_baseN, a2_addr_baseN : unsigned(11 downto 0);
   signal frac_S_3_s1, frac_S_3_s2, frac_T_3_s1, frac_T_3_s2 : signed(5 downto 0);
   signal texmode_3_s1, texmode_3_s2 : unsigned(1 downto 0);
   signal frac_S_2m, frac_T_2m : signed(5 downto 0);
   signal texmode_m : unsigned(1 downto 0);
   signal r_calcR0, r1_calcR0, r2_calcR0 : unsigned(12 downto 0);
   signal r_calcR1, r1_calcR1, r2_calcR1 : unsigned(12 downto 0);
   signal r_calcR2, r1_calcR2, r2_calcR2 : unsigned(12 downto 0);
   signal r_calcR3, r1_calcR3, r2_calcR3 : unsigned(12 downto 0);
   signal r_frac_S, r1_frac_S, r2_frac_S : unsigned(4 downto 0);
   signal r_frac_T, r1_frac_T, r2_frac_T : unsigned(4 downto 0);
   signal r_tile, r1_tile, r2_tile : tsettings_tile;
   signal r_size : unsigned(1 downto 0);
   signal f_mul1, f1_mul1, f2_mul1 : tfilter_mul;
   signal f_mul2, f1_mul2, f2_mul2 : tfilter_mul;
   signal f_base, f1_base, f2_base : tcolor4_u9;
   signal f_flat, f1_flat, f2_flat : tcolor4_u9;
   signal f_mode, f1_mode, f2_mode : unsigned(1 downto 0);

begin

   process (clk1x)
   begin
      if rising_edge(clk1x) then
         if (trigger = '1') then
            a1_index_S <= index_S;
            a1_index_S1 <= index_S1;
            a1_index_S2 <= index_S2;
            a1_index_S3 <= index_S3;
            a1_index_SN <= index_SN;
            a1_index_T <= index_T;
            a1_index_TN <= index_TN;
            a1_frac_S <= frac_S;
            a1_frac_T <= frac_T;
            a1_settings_tile <= settings_tile;
            a1_addr_base <= d_addr_base;
            a1_addr_baseN <= d_addr_baseN;
            frac_S_3_s1 <= frac_S_2m; frac_T_3_s1 <= frac_T_2m; texmode_3_s1 <= texmode_m;
         end if;
         if (step2 = '1') then
            a2_index_S <= index_S;
            a2_index_S1 <= index_S1;
            a2_index_S2 <= index_S2;
            a2_index_S3 <= index_S3;
            a2_index_SN <= index_SN;
            a2_index_T <= index_T;
            a2_index_TN <= index_TN;
            a2_frac_S <= frac_S;
            a2_frac_T <= frac_T;
            a2_settings_tile <= settings_tile;
            a2_addr_base <= d_addr_base;
            a2_addr_baseN <= d_addr_baseN;
            frac_S_3_s2 <= frac_S_2m; frac_T_3_s2 <= frac_T_2m; texmode_3_s2 <= texmode_m;
         end if;
      end if;
   end process;
   q_index_S <= a2_index_S when (step2 = '1') else a1_index_S;
   q_index_S1 <= a2_index_S1 when (step2 = '1') else a1_index_S1;
   q_index_S2 <= a2_index_S2 when (step2 = '1') else a1_index_S2;
   q_index_S3 <= a2_index_S3 when (step2 = '1') else a1_index_S3;
   q_index_SN <= a2_index_SN when (step2 = '1') else a1_index_SN;
   q_index_T <= a2_index_T when (step2 = '1') else a1_index_T;
   q_index_TN <= a2_index_TN when (step2 = '1') else a1_index_TN;
   q_frac_S <= a2_frac_S when (step2 = '1') else a1_frac_S;
   q_frac_T <= a2_frac_T when (step2 = '1') else a1_frac_T;
   q_settings_tile <= a2_settings_tile when (step2 = '1') else a1_settings_tile;
   q_addr_base <= a2_addr_base when (step2 = '1') else a1_addr_base;
   q_addr_baseN <= a2_addr_baseN when (step2 = '1') else a1_addr_baseN;

   process (clk1x)
   begin
      if rising_edge(clk1x) then
         if (trigger = '1') then r1_calcR0 <= addr_calcR0; r1_calcR1 <= addr_calcR1; r1_calcR2 <= addr_calcR2; r1_calcR3 <= addr_calcR3; r1_frac_S <= q_frac_S; r1_frac_T <= q_frac_T; r1_tile <= q_settings_tile; end if;
         if (step2 = '1') then r2_calcR0 <= addr_calcR0; r2_calcR1 <= addr_calcR1; r2_calcR2 <= addr_calcR2; r2_calcR3 <= addr_calcR3; r2_frac_S <= q_frac_S; r2_frac_T <= q_frac_T; r2_tile <= q_settings_tile; end if;
      end if;
   end process;
   r_calcR0 <= r2_calcR0 when (step2 = '1') else r1_calcR0;
   r_calcR1 <= r2_calcR1 when (step2 = '1') else r1_calcR1;
   r_calcR2 <= r2_calcR2 when (step2 = '1') else r1_calcR2;
   r_calcR3 <= r2_calcR3 when (step2 = '1') else r1_calcR3;
   r_frac_S <= r2_frac_S when (step2 = '1') else r1_frac_S;
   r_frac_T <= r2_frac_T when (step2 = '1') else r1_frac_T;
   r_tile <= r2_tile when (step2 = '1') else r1_tile;
   r_size <= r_tile.Tile_size;

   process (clk1x)
   begin
      if rising_edge(clk1x) then
         if (trigger = '1') then f1_mul1 <= filter_mul1; f1_mul2 <= filter_mul2; f1_base <= filter_sub1_b; f1_flat <= tex_color(0); f1_mode <= texmode; end if;
         if (step2 = '1') then f2_mul1 <= filter_mul1; f2_mul2 <= filter_mul2; f2_base <= filter_sub1_b; f2_flat <= tex_color(0); f2_mode <= texmode; end if;
      end if;
   end process;
   f_mul1 <= f2_mul1 when (step2 = '1') else f1_mul1;
   f_mul2 <= f2_mul2 when (step2 = '1') else f1_mul2;
   f_base <= f2_base when (step2 = '1') else f1_base;
   f_flat <= f2_flat when (step2 = '1') else f1_flat;
   f_mode <= f2_mode when (step2 = '1') else f1_mode;
   d_addr_base <= to_unsigned(to_integer(settings_tile.Tile_TmemAddr) + (to_integer(index_T)  * to_integer(settings_tile.Tile_line)), 12);
   d_addr_baseN <= to_unsigned(to_integer(settings_tile.Tile_TmemAddr) + (to_integer(index_TN) * to_integer(settings_tile.Tile_line)), 12);

   -- address select
   process (all)
   begin
      
      if (settings_otherModes.cycleType = "10") then
      
         if (q_settings_tile.Tile_size = SIZE_8BIT or q_settings_tile.Tile_format = FORMAT_YUV) then
            addr_calcS0 <= "00" & q_index_S  & '0';
            addr_calcS1 <= "00" & q_index_S1 & '0';
            addr_calcS2 <= "00" & q_index_S2 & '0';
            addr_calcS3 <= "00" & q_index_S3 & '0';
         elsif (q_settings_tile.Tile_size = SIZE_16BIT or q_settings_tile.Tile_size = SIZE_32BIT) then
            addr_calcS0 <= "0" & q_index_S  & "00";
            addr_calcS1 <= "0" & q_index_S1 & "00";
            addr_calcS2 <= "0" & q_index_S2 & "00";
            addr_calcS3 <= "0" & q_index_S3 & "00";
         else
            addr_calcS0 <= "000" & q_index_S;
            addr_calcS1 <= "000" & q_index_S1;
            addr_calcS2 <= "000" & q_index_S2;
            addr_calcS3 <= "000" & q_index_S3;
         end if;
      
         addr_calcT0 <= addr_calcS0 + (q_addr_base(8 downto 0) & "0000");
         addr_calcT1 <= addr_calcS1 + (q_addr_base(8 downto 0) & "0000");
         addr_calcT2 <= addr_calcS2 + (q_addr_base(8 downto 0) & "0000");
         addr_calcT3 <= addr_calcS3 + (q_addr_base(8 downto 0) & "0000");
         
      else
      
         if (q_settings_tile.Tile_size = SIZE_8BIT or q_settings_tile.Tile_format = FORMAT_YUV) then
            addr_calcS0 <= "00" & q_index_S  & '0';
            addr_calcS1 <= "00" & q_index_SN & '0';
            addr_calcS2 <= "00" & q_index_S  & '0';
            addr_calcS3 <= "00" & q_index_SN & '0';
         elsif (q_settings_tile.Tile_size = SIZE_16BIT or q_settings_tile.Tile_size = SIZE_32BIT) then
            addr_calcS0 <= "0" & q_index_S  & "00";
            addr_calcS1 <= "0" & q_index_SN & "00";
            addr_calcS2 <= "0" & q_index_S  & "00";
            addr_calcS3 <= "0" & q_index_SN & "00";
         else
            addr_calcS0 <= "000" & q_index_S;
            addr_calcS1 <= "000" & q_index_SN;
            addr_calcS2 <= "000" & q_index_S;
            addr_calcS3 <= "000" & q_index_SN;
         end if;
      
         addr_calcT0 <= addr_calcS0 + (q_addr_base(8 downto 0)  & "0000");
         addr_calcT1 <= addr_calcS1 + (q_addr_base(8 downto 0)  & "0000");
         addr_calcT2 <= addr_calcS2 + (q_addr_baseN(8 downto 0) & "0000");
         addr_calcT3 <= addr_calcS3 + (q_addr_baseN(8 downto 0) & "0000");
      
      end if;
     
      addr_calcR0 <= addr_calcT0;
      addr_calcR1 <= addr_calcT1;
      addr_calcR2 <= addr_calcT2;
      addr_calcR3 <= addr_calcT3;
      
      if (settings_otherModes.cycleType = "10" or q_index_T = q_index_TN) then
         if (q_index_T(0) = '1') then
            addr_calcR0(3) <= not addr_calcT0(3);
            addr_calcR1(3) <= not addr_calcT1(3);
            addr_calcR2(3) <= not addr_calcT2(3);
            addr_calcR3(3) <= not addr_calcT3(3);
         end if;
      elsif (q_index_T(0) = '1') then
         addr_calcR0(3) <= not addr_calcT0(3);
         addr_calcR1(3) <= not addr_calcT1(3);
      else
         addr_calcR2(3) <= not addr_calcT2(3);
         addr_calcR3(3) <= not addr_calcT3(3);
      end if;
      
      select0next <= r_calcR0(12) & r_calcR0(3) & (not r_calcR0(2));
      select1next <= r_calcR1(12) & r_calcR1(3) & (not r_calcR1(2));
      select2next <= r_calcR2(12) & r_calcR2(3) & (not r_calcR2(2));
      select3next <= r_calcR3(12) & r_calcR3(3) & (not r_calcR3(2));
         
      if    (select0next(1 downto 0) = "00") then tex_addr(0) <= std_logic_vector(r_calcR0(11 downto 4)); tex_addr(4) <= std_logic_vector(r_calcR0(11 downto 4)); 
      elsif (select1next(1 downto 0) = "00") then tex_addr(0) <= std_logic_vector(r_calcR1(11 downto 4)); tex_addr(4) <= std_logic_vector(r_calcR1(11 downto 4)); 
      elsif (select2next(1 downto 0) = "00") then tex_addr(0) <= std_logic_vector(r_calcR2(11 downto 4)); tex_addr(4) <= std_logic_vector(r_calcR2(11 downto 4)); 
      elsif (select3next(1 downto 0) = "00") then tex_addr(0) <= std_logic_vector(r_calcR3(11 downto 4)); tex_addr(4) <= std_logic_vector(r_calcR3(11 downto 4));
      else tex_addr(0) <= (others => '0'); tex_addr(4) <= (others => '0'); end if;
      
      if    (select0next(1 downto 0) = "01") then tex_addr(1) <= std_logic_vector(r_calcR0(11 downto 4)); tex_addr(5) <= std_logic_vector(r_calcR0(11 downto 4)); 
      elsif (select1next(1 downto 0) = "01") then tex_addr(1) <= std_logic_vector(r_calcR1(11 downto 4)); tex_addr(5) <= std_logic_vector(r_calcR1(11 downto 4)); 
      elsif (select2next(1 downto 0) = "01") then tex_addr(1) <= std_logic_vector(r_calcR2(11 downto 4)); tex_addr(5) <= std_logic_vector(r_calcR2(11 downto 4)); 
      elsif (select3next(1 downto 0) = "01") then tex_addr(1) <= std_logic_vector(r_calcR3(11 downto 4)); tex_addr(5) <= std_logic_vector(r_calcR3(11 downto 4));
      else tex_addr(1) <= (others => '0'); tex_addr(5) <= (others => '0'); end if;
      
      if    (select0next(1 downto 0) = "10") then tex_addr(2) <= std_logic_vector(r_calcR0(11 downto 4)); tex_addr(6) <= std_logic_vector(r_calcR0(11 downto 4)); 
      elsif (select1next(1 downto 0) = "10") then tex_addr(2) <= std_logic_vector(r_calcR1(11 downto 4)); tex_addr(6) <= std_logic_vector(r_calcR1(11 downto 4)); 
      elsif (select2next(1 downto 0) = "10") then tex_addr(2) <= std_logic_vector(r_calcR2(11 downto 4)); tex_addr(6) <= std_logic_vector(r_calcR2(11 downto 4)); 
      elsif (select3next(1 downto 0) = "10") then tex_addr(2) <= std_logic_vector(r_calcR3(11 downto 4)); tex_addr(6) <= std_logic_vector(r_calcR3(11 downto 4));
      else tex_addr(2) <= (others => '0'); tex_addr(6) <= (others => '0'); end if;
      
      if    (select0next(1 downto 0) = "11") then tex_addr(3) <= std_logic_vector(r_calcR0(11 downto 4)); tex_addr(7) <= std_logic_vector(r_calcR0(11 downto 4)); 
      elsif (select1next(1 downto 0) = "11") then tex_addr(3) <= std_logic_vector(r_calcR1(11 downto 4)); tex_addr(7) <= std_logic_vector(r_calcR1(11 downto 4)); 
      elsif (select2next(1 downto 0) = "11") then tex_addr(3) <= std_logic_vector(r_calcR2(11 downto 4)); tex_addr(7) <= std_logic_vector(r_calcR2(11 downto 4)); 
      elsif (select3next(1 downto 0) = "11") then tex_addr(3) <= std_logic_vector(r_calcR3(11 downto 4)); tex_addr(7) <= std_logic_vector(r_calcR3(11 downto 4));
      else tex_addr(3) <= (others => '0'); tex_addr(7) <= (others => '0'); end if;
   
      if (settings_otherModes.enTlut = '1' or r_size = SIZE_32BIT) then
         select0next(2) <= '0';
         select1next(2) <= '0';
         select2next(2) <= '0';
         select3next(2) <= '0';
      end if;
      
      if (settings_otherModes.enTlut = '1') then
         case (settings_tile_1.Tile_size) is
            when SIZE_4BIT =>
               tex_addr(4) <= std_logic_vector(settings_tile_1.Tile_palette) & std_logic_vector(tex4_0);
               tex_addr(5) <= std_logic_vector(settings_tile_1.Tile_palette) & std_logic_vector(tex4_1);
               tex_addr(6) <= std_logic_vector(settings_tile_1.Tile_palette) & std_logic_vector(tex4_2);
               tex_addr(7) <= std_logic_vector(settings_tile_1.Tile_palette) & std_logic_vector(tex4_3);
               
            when SIZE_8BIT =>
               tex_addr(4) <= std_logic_vector(tex8_0);
               tex_addr(5) <= std_logic_vector(tex8_1);
               tex_addr(6) <= std_logic_vector(tex8_2);
               tex_addr(7) <= std_logic_vector(tex8_3);
               
            when SIZE_16BIT =>
               tex_addr(4) <= std_logic_vector(tex_in0(15 downto 8));
               tex_addr(5) <= std_logic_vector(tex_in1(15 downto 8));
               tex_addr(6) <= std_logic_vector(tex_in2(15 downto 8));
               tex_addr(7) <= std_logic_vector(tex_in3(15 downto 8));
   
            when SIZE_32BIT =>
               tex_addr(4) <= std_logic_vector(tex_in0(15 downto 8));
               tex_addr(5) <= std_logic_vector(tex_in1(15 downto 8));
               tex_addr(6) <= std_logic_vector(tex_in2(15 downto 8));
               tex_addr(7) <= std_logic_vector(tex_in3(15 downto 8));
               
            when others => null;
         end case;
      end if;
      
      PaletteAddr(0) <= tex_addr(4);
      PaletteAddr(1) <= tex_addr(5);
      PaletteAddr(2) <= tex_addr(6);
      PaletteAddr(3) <= tex_addr(7);

      -- synthesis translate_off
      export_TextureAddr(0) <= r_calcR0(12 downto 1);
      export_TextureAddr(0)(1) <= not r_calcR0(2);      
      export_TextureAddr(1) <= r_calcR1(12 downto 1);
      export_TextureAddr(1)(1) <= not r_calcR1(2);
      export_TextureAddr(2) <= r_calcR2(12 downto 1);
      export_TextureAddr(2)(1) <= not r_calcR2(2);
      export_TextureAddr(3) <= r_calcR3(12 downto 1);
      export_TextureAddr(3)(1) <= not r_calcR3(2);
      if (r_size = SIZE_8BIT or r_size = SIZE_4BIT) then
         export_TextureAddr(0)(0) <= not r_calcR0(1); 
         export_TextureAddr(1)(0) <= not r_calcR1(1); 
         export_TextureAddr(2)(0) <= not r_calcR2(1); 
         export_TextureAddr(3)(0) <= not r_calcR3(1); 
      end if;      
      if (r_size = SIZE_16BIT and q_settings_tile.Tile_format = FORMAT_YUV) then
         export_TextureAddr(0)(0) <= '0';
      end if;
      -- synthesis translate_on
      
      pal4Index0Next   <= not r_calcR0(1 downto 0);
      pal4Index1Next   <= not r_calcR1(1 downto 0);
      pal4Index2Next   <= not r_calcR2(1 downto 0);
      pal4Index3Next   <= not r_calcR3(1 downto 0);
      pal8Index0Next   <= not r_calcR0(1);
      pal8Index1Next   <= not r_calcR1(1);
      pal8Index2Next   <= not r_calcR2(1);
      pal8Index3Next   <= not r_calcR3(1);
      
   end process;
   
   settings_tile_1 <= settings_tile1_1 when (step2 = '1') else settings_tile0_1; 
   
   frac_S_1   <= frac_S_1_s2   when (step2 = '1') else frac_S_1_s1;  
   frac_T_1   <= frac_T_1_s2   when (step2 = '1') else frac_T_1_s1;  
                                                       
   select0    <= select0_s2    when (step2 = '1') else select0_s1;   
   select1    <= select1_s2    when (step2 = '1') else select1_s1;   
   select2    <= select2_s2    when (step2 = '1') else select2_s1;   
   select3    <= select3_s2    when (step2 = '1') else select3_s1;   
                                                       
   pal4Index0 <= pal4Index0_s2 when (step2 = '1') else pal4Index0_s1;
   pal4Index1 <= pal4Index1_s2 when (step2 = '1') else pal4Index1_s1;
   pal4Index2 <= pal4Index2_s2 when (step2 = '1') else pal4Index2_s1;
   pal4Index3 <= pal4Index3_s2 when (step2 = '1') else pal4Index3_s1;
                                                       
   pal8Index0 <= pal8Index0_s2 when (step2 = '1') else pal8Index0_s1;
   pal8Index1 <= pal8Index1_s2 when (step2 = '1') else pal8Index1_s1;
   pal8Index2 <= pal8Index2_s2 when (step2 = '1') else pal8Index2_s1;
   pal8Index3 <= pal8Index3_s2 when (step2 = '1') else pal8Index3_s1;
   
   -- synthesis translate_off
   addr_base_1  <= addr_base2_1  when (step2 = '1') else addr_base1_1; 
   addr_base_1N <= addr_base2_1N when (step2 = '1') else addr_base1_1N;
   -- synthesis translate_on
   
   process (clk1x)
   begin
      if rising_edge(clk1x) then
      
         if (trigger = '1' or step2 = '1') then
            tex_data_1 <= tex_data_in;
            pal_data_1 <= PaletteRamData;
         end if;

         if (trigger = '1') then
         
            settings_tile0_1 <= r_tile;
         
            frac_S_1_s1 <= r_frac_S;
            frac_T_1_s1 <= r_frac_T;
            
            select0_s1 <= to_integer(select0next);
            select1_s1 <= to_integer(select1next);
            select2_s1 <= to_integer(select2next);
            select3_s1 <= to_integer(select3next);
            
            pal4Index0_s1 <= pal4Index0Next;
            pal4Index1_s1 <= pal4Index1Next;
            pal4Index2_s1 <= pal4Index2Next;
            pal4Index3_s1 <= pal4Index3Next;
            
            pal8Index0_s1 <= pal8Index0Next;
            pal8Index1_s1 <= pal8Index1Next;
            pal8Index2_s1 <= pal8Index2Next;
            pal8Index3_s1 <= pal8Index3Next;
            
            -- synthesis translate_off
            addr_base1_1  <= q_addr_base;
            addr_base1_1N <= q_addr_baseN;
            -- synthesis translate_on
            
         end if;
         
         if (step2 = '1') then
            
            settings_tile1_1 <= r_tile;
            
            frac_S_1_s2 <= r_frac_S;
            frac_T_1_s2 <= r_frac_T;
            
            select0_s2 <= to_integer(select0next);
            select1_s2 <= to_integer(select1next);
            select2_s2 <= to_integer(select2next);
            select3_s2 <= to_integer(select3next);
            
            pal4Index0_s2 <= pal4Index0Next;
            pal4Index1_s2 <= pal4Index1Next;
            pal4Index2_s2 <= pal4Index2Next;
            pal4Index3_s2 <= pal4Index3Next;
            
            pal8Index0_s2 <= pal8Index0Next;
            pal8Index1_s2 <= pal8Index1Next;
            pal8Index2_s2 <= pal8Index2Next;
            pal8Index3_s2 <= pal8Index3Next;
            
            -- synthesis translate_off
            addr_base2_1  <= q_addr_base;
            addr_base2_1N <= q_addr_baseN;
            -- synthesis translate_on
            
         end if;
      
      end if;
   end process;
   
   tex_data <= tex_data_in    when (mode2 = '0') else tex_data_1;
   pal_data <= PaletteRamData when (mode2 = '0') else pal_data_1;
   
   -- data select   
   tex_in0 <= unsigned(tex_data(select0));
   tex_in1 <= unsigned(tex_data(select1));
   tex_in2 <= unsigned(tex_data(select2));
   tex_in3 <= unsigned(tex_data(select3));
   tex_in4 <= unsigned(tex_data((select0 mod 4) + 4));
   tex_in5 <= unsigned(tex_data((select1 mod 4) + 4));
   tex_in6 <= unsigned(tex_data((select2 mod 4) + 4));
   tex_in7 <= unsigned(tex_data((select3 mod 4) + 4));
   
   tex4_0 <= tex_in0( 3 downto  0) when (pal4Index0 = "00") else
             tex_in0( 7 downto  4) when (pal4Index0 = "01") else
             tex_in0(11 downto  8) when (pal4Index0 = "10") else
             tex_in0(15 downto 12);
                     
   tex4_1 <= tex_in1( 3 downto  0) when (pal4Index1 = "00") else
             tex_in1( 7 downto  4) when (pal4Index1 = "01") else
             tex_in1(11 downto  8) when (pal4Index1 = "10") else
             tex_in1(15 downto 12);
                     
   tex4_2 <= tex_in2( 3 downto  0) when (pal4Index2 = "00") else
             tex_in2( 7 downto  4) when (pal4Index2 = "01") else
             tex_in2(11 downto  8) when (pal4Index2 = "10") else
             tex_in2(15 downto 12);
                     
   tex4_3 <= tex_in3( 3 downto  0) when (pal4Index3 = "00") else
             tex_in3( 7 downto  4) when (pal4Index3 = "01") else
             tex_in3(11 downto  8) when (pal4Index3 = "10") else
             tex_in3(15 downto 12);
   
   tex8_0 <= tex_in0(15 downto 8) when (pal8Index0 = '1') else tex_in0(7 downto 0);
   tex8_1 <= tex_in1(15 downto 8) when (pal8Index1 = '1') else tex_in1(7 downto 0); 
   tex8_2 <= tex_in2(15 downto 8) when (pal8Index2 = '1') else tex_in2(7 downto 0); 
   tex8_3 <= tex_in3(15 downto 8) when (pal8Index3 = '1') else tex_in3(7 downto 0); 
   
   texY   <= tex_in4(15 downto 8) when (pal8Index0 = '1') else tex_in4(7 downto 0); 
   
   iRDP_TexSingle0 : entity work.RDP_TexSingle generic map (hasYUV => '1')
   port map
   (
      clk1x                => clk1x,              
      trigger              => trigger,  
      step2                => step2,
      mode2                => mode2,
                                             
      error_texMode_out    => error_texMode,      
                                             
      settings_otherModes  => settings_otherModes,
      settings_Convert     => settings_Convert, 
      settings_tile_1      => settings_tile_1,      
      settings_tile_2      => settings_tile_2,       
                                            
      data4                => tex4_0,
      data8                => tex8_0,
      data16               => tex_in0,
      data32               => tex_in0 & tex_in4,  
      dataY                => texY,
      palette16            => unsigned(pal_data(0)),     
      
      -- synthesis translate_off
      addr_base_1          => addr_base_1,       
      tex_palette_addr     => tex_addr(4),
                                            
      export_TexFt_addr    => exportNext_TexFt_addr(0), 
      export_TexFt_data    => exportNext_TexFt_data(0), 
      export_TexFt_db1     => exportNext_TexFt_db1(0),  
      export_TexFt_db3     => exportNext_TexFt_db3(0),  
      -- synthesis translate_on
      
      tex_color            => tex_color(0)
   );
   
   iRDP_TexSingle1 : entity work.RDP_TexSingle generic map (hasYUV => '0')
   port map
   (
      clk1x                => clk1x,              
      trigger              => trigger,            
      step2                => step2,
      mode2                => mode2,
                                             
      settings_otherModes  => settings_otherModes,
      settings_Convert     => settings_Convert, 
      settings_tile_1      => settings_tile_1,      
      settings_tile_2      => settings_tile_2,       
                                            
      data4                => tex4_1,
      data8                => tex8_1,
      data16               => tex_in1,
      data32               => tex_in1 & tex_in5,  
      dataY                => 8x"00",
      palette16            => unsigned(pal_data(1)), 
      
      -- synthesis translate_off
      addr_base_1          => addr_base_1,       
      tex_palette_addr     => tex_addr(5),
                                            
      export_TexFt_addr    => exportNext_TexFt_addr(1), 
      export_TexFt_data    => exportNext_TexFt_data(1), 
      export_TexFt_db1     => exportNext_TexFt_db1(1),  
      export_TexFt_db3     => exportNext_TexFt_db3(1),  
      -- synthesis translate_on
      
      tex_color            => tex_color(1)
   );
   
   iRDP_TexSingle2 : entity work.RDP_TexSingle generic map (hasYUV => '0')
   port map
   (
      clk1x                => clk1x,              
      trigger              => trigger,
      step2                => step2,
      mode2                => mode2,
                                             
      settings_otherModes  => settings_otherModes,
      settings_Convert     => settings_Convert, 
      settings_tile_1      => settings_tile_1,      
      settings_tile_2      => settings_tile_2,      
                                            
      data4                => tex4_2,
      data8                => tex8_2,
      data16               => tex_in2,
      data32               => tex_in2 & tex_in6,  
      dataY                => 8x"00",
      palette16            => unsigned(pal_data(2)), 
      
      -- synthesis translate_off
      addr_base_1          => addr_base_1N,       
      tex_palette_addr     => tex_addr(6),
                                            
      export_TexFt_addr    => exportNext_TexFt_addr(2), 
      export_TexFt_data    => exportNext_TexFt_data(2), 
      export_TexFt_db1     => exportNext_TexFt_db1(2),  
      export_TexFt_db3     => exportNext_TexFt_db3(2),  
      -- synthesis translate_on
      
      tex_color            => tex_color(2)
   );
   
   iRDP_TexSingle3 : entity work.RDP_TexSingle generic map (hasYUV => '0')
   port map
   (
      clk1x                => clk1x,              
      trigger              => trigger,
      step2                => step2,
      mode2                => mode2,           
                                             
      settings_otherModes  => settings_otherModes,
      settings_Convert     => settings_Convert, 
      settings_tile_1      => settings_tile_1,      
      settings_tile_2      => settings_tile_2,      
                                            
      data4                => tex4_3,
      data8                => tex8_3,
      data16               => tex_in3,
      data32               => tex_in3 & tex_in7,  
      dataY                => 8x"00",
      palette16            => unsigned(pal_data(3)),    
      
      -- synthesis translate_off
      addr_base_1          => addr_base_1N,       
      tex_palette_addr     => tex_addr(7),
                                            
      export_TexFt_addr    => exportNext_TexFt_addr(3), 
      export_TexFt_data    => exportNext_TexFt_data(3), 
      export_TexFt_db1     => exportNext_TexFt_db1(3),  
      export_TexFt_db3     => exportNext_TexFt_db3(3),  
      -- synthesis translate_on
      
      tex_color            => tex_color(3)
   );
   
   settings_tile_2 <= settings_tile1_2 when (step2 = '1') else settings_tile0_2; 
   
   -- filtering 
   process (all)
   begin
   
      if (to_integer(frac_S_1) + to_integer(frac_T_1) >= 16#20#) then
         frac_S_2_calc <= to_signed(16#20#, 6) - ('0' & signed(frac_S_1));
         frac_T_2_calc <= to_signed(16#20#, 6) - ('0' & signed(frac_T_1));
      else
         frac_S_2_calc <= '0' & signed(frac_S_1);
         frac_T_2_calc <= '0' & signed(frac_T_1);
      end if;
      
      texmode_calc <= TEXMODE_UNFILTERED;
      if (DISABLEFILTER = '0' and (settings_otherModes.sampleType = '1' or settings_otherModes.enTlut = '1')) then
         if (to_integer(frac_S_1) + to_integer(frac_T_1) >= 16#20#) then
            texmode_calc <= TEXMODE_UPPER;
         else
            texmode_calc <= TEXMODE_LOWER;
         end if;
      end if;
      if ((settings_otherModes.biLerp0 = '0' or (settings_otherModes.biLerp1 = '0' and settings_otherModes.convertOne = '1')) and settings_otherModes.cycleType(1) = '0') then
         texmode_calc <= TEXMODE_UNFILTERED;
      end if;
         
   end process;
   
   process (clk1x)
   begin
      if rising_edge(clk1x) then
      
         if (trigger = '1') then
         
            settings_tile0_2 <= settings_tile_1;
            frac_S_2_s1      <= frac_S_2_calc;
            frac_T_2_s1      <= frac_T_2_calc;
            texmode_s1       <= texmode_calc;
         
         end if;
         
         if (step2 = '1') then
            
            settings_tile1_2 <= settings_tile_1;
            frac_S_2_s2      <= frac_S_2_calc;
            frac_T_2_s2      <= frac_T_2_calc;
            texmode_s2       <= texmode_calc;
            
         end if;
      
      end if;
   end process;
   
   frac_S_2 <= frac_S_3_s2 when (step2 = '1') else frac_S_3_s1;
   
   frac_S_2m <= frac_S_2_s2 when (step2 = '1') else frac_S_2_s1;
   frac_T_2 <= frac_T_3_s2 when (step2 = '1') else frac_T_3_s1;
   frac_T_2m <= frac_T_2_s2 when (step2 = '1') else frac_T_2_s1;
   texmode <= texmode_3_s2 when (step2 = '1') else texmode_3_s1;
   texmode_m <= texmode_s2 when (step2 = '1') else texmode_s1;
   
   
   filter_sub1_a <= tex_color(2) when (texmode(0) = '0') else tex_color(1);
   filter_sub1_b <= tex_color(3) when (texmode(0) = '0') else tex_color(0);
   filter_sub2_a <= tex_color(1) when (texmode(0) = '0') else tex_color(2);
   filter_sub2_b <= tex_color(3) when (texmode(0) = '0') else tex_color(0);
   
   process (all)
   begin
      for i in 0 to 3 loop
      
         filter_sub1(i) <= ("00" & signed(filter_sub1_a(i)(7 downto 0))) - ("00" & signed(filter_sub1_b(i)(7 downto 0)));
         filter_sub2(i) <= ("00" & signed(filter_sub2_a(i)(7 downto 0))) - ("00" & signed(filter_sub2_b(i)(7 downto 0)));
         
         filter_mul1(i) <= frac_S_2 * filter_sub1(i);
         filter_mul2(i) <= frac_T_2 * filter_sub2(i);
         
         filter_sum1(i) <= f_mul1(i) + f_mul2(i) + to_signed(16#10#, 16);
         filter_sum2(i) <= (3x"0" & signed(f_base(i)(7 downto 0))) + filter_sum1(i)(15 downto 5);
         
      end loop;
   end process;
   
   tex_color_select(0) <= f_flat(0) when (f_mode = TEXMODE_UNFILTERED) else '0' & unsigned(filter_sum2(0)(7 downto 0));
   tex_color_select(1) <= f_flat(1) when (f_mode = TEXMODE_UNFILTERED) else '0' & unsigned(filter_sum2(1)(7 downto 0));
   tex_color_select(2) <= f_flat(2) when (f_mode = TEXMODE_UNFILTERED) else '0' & unsigned(filter_sum2(2)(7 downto 0));
   tex_alpha_select    <= f_flat(3)(7 downto 0) when (f_mode = TEXMODE_UNFILTERED) else unsigned(filter_sum2(3)(7 downto 0));  
   
   process (clk1x)
   begin
      if rising_edge(clk1x) then
         
         -- STAGE_PALETTE
      
         if (trigger = '1') then
         
            tex_color_outnext(0) <= tex_color_select(0);
            tex_color_outnext(1) <= tex_color_select(1);
            tex_color_outnext(2) <= tex_color_select(2);
            tex_alpha_outnext    <= tex_alpha_select;
            
            if (mode2 = '1') then
               tex2_color_outnext(0) <= tex_color_next2(0);
               tex2_color_outnext(1) <= tex_color_next2(1);
               tex2_color_outnext(2) <= tex_color_next2(2);
               tex2_alpha_outnext    <= tex_alpha_next2;
            else
               tex2_color_outnext(0) <= tex_color_outnext(0);
               tex2_color_outnext(1) <= tex_color_outnext(1);
               tex2_color_outnext(2) <= tex_color_outnext(2);
               tex2_alpha_outnext    <= tex_alpha_outnext;   
            end if;
            
            -- synthesis translate_off
            export_TexFt_addr <= exportNext_TexFt_addr; 
            export_TexFt_data <= exportNext_TexFt_data; 
            export_TexFt_db1  <= exportNext_TexFt_db1; 
            export_TexFt_db3  <= exportNext_TexFt_db3; 
            export_TexFt_mode <= texmode;
            -- synthesis translate_on
         
         end if;
         
         if (step2 = '1') then
         
            tex_color_next2(0) <= tex_color_select(0);
            tex_color_next2(1) <= tex_color_select(1);
            tex_color_next2(2) <= tex_color_select(2);
            tex_alpha_next2    <= tex_alpha_select;
         
            tex_color_outnext2(0) <= tex_color_next2(0);
            tex_color_outnext2(1) <= tex_color_next2(1);
            tex_color_outnext2(2) <= tex_color_next2(2);
            tex_alpha_outnext2    <= tex_alpha_next2;   
            
            tex2_color_outnext2(0) <= tex_color_outnext(0);
            tex2_color_outnext2(1) <= tex_color_outnext(1);
            tex2_color_outnext2(2) <= tex_color_outnext(2);
            tex2_alpha_outnext2    <= tex_alpha_outnext;   
          
            -- synthesis translate_off
            export2_TexFt_addr <= exportNext_TexFt_addr; 
            export2_TexFt_data <= exportNext_TexFt_data; 
            export2_TexFt_db1  <= exportNext_TexFt_db1; 
            export2_TexFt_db3  <= exportNext_TexFt_db3; 
            export2_TexFt_mode <= texmode;
            -- synthesis translate_on
         
         end if;
      
         -- STAGE_TEXSELECT 
      
         if (trigger = '1') then
            tex_color_out  <= tex_color_outnext; 
            tex_alpha_out  <= tex_alpha_outnext; 
            tex2_color_out <= tex2_color_outnext;
            tex2_alpha_out <= tex2_alpha_outnext;
            if (mode2 = '1') then
               tex2_color_outnext2 <= tex_color_select;
               tex2_alpha_outnext2 <= tex_alpha_select; 
            end if;
         end if;
         
         if (step2 = '1') then
            tex_color_out  <= tex_color_outnext2; 
            tex_alpha_out  <= tex_alpha_outnext2; 
            tex2_color_out <= tex2_color_outnext2;
            tex2_alpha_out <= tex2_alpha_outnext2; 
         end if;
         
      end if;
   end process;
   
   -- copy mode data
   process (clk1x)
   begin
      if rising_edge(clk1x) then
      
         if (trigger = '1') then
            
            if (settings_otherModes.enTlut = '1') then
               tex_copy(15 downto  0) <= unsigned(tex_data(7));
               tex_copy(31 downto 16) <= unsigned(tex_data(6));
               tex_copy(47 downto 32) <= unsigned(tex_data(5));
               tex_copy(63 downto 48) <= unsigned(tex_data(4));
            else
               tex_copy <= tex_copy_read;
            end if;
         
         end if;
      
      end if;
   end process;
   
   process (clk1x)
   begin
      if rising_edge(clk1x) then
   
         if (trigger = '1') then
         
            tex_copy_read(15 downto  0) <= tex_in3;
            tex_copy_read(31 downto 16) <= tex_in2;
            tex_copy_read(47 downto 32) <= tex_in1;
            tex_copy_read(63 downto 48) <= tex_in0;
            
         end if;
      end if;
   end process;
   
   
end architecture;





