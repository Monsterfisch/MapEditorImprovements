# 73 frozen water: what is known (map-editor-improvements 1.0.134, not built)
- Saved maps hold 0 in the ground picture layer (section 1033) for sea, river, ford, marsh and beach
  tiles (checked all 867 maps/saves): their pictures are made at load by updateGfxLayer (VAN 0x509180).
- Water uses two layers: GfxLayer (+0x52480) and PillarGFXLayer (+0xC80E0, OpenSHC name). River:
  gfx = first[tile_sea8] + 0x214, pillar = 0x23 + (random & 15) with a decoration test (VAN 0x4FBE70),
  else 0x20 (VAN 0x5094A3..0x509559). Ford: gfx first[tile_sea8] + 0x29C (0x509608).
- tile_sea8 (slot 5, 1060 pictures) offsets used by the code: 0xCC/0xEC/0x10C/0x12C/0x14C (+4*k, VAN
  0x50FD36..), 0x214/0x234/0x254/0x274/0x294/0x2DC/0x2FC/0x30C/0x40C/0x414/0x41C (VAN 0x50D341..0x50E983).
  tile_sea_new_01 (slot 166): 0x5C4, 0x5D0, 0x5DC/0x5E2/0x5EE (rocky tiles in sea by height, 0x50B398).
- Contact sheet: %TEMP%\shcw\mapedit3\gm\tsheet.py (tile gm decoder, 1-based labels); tile_sea8 145-188
  and 765-800 are white foam.
- Open: which offsets are sea open/shore/beach/cliff and shade, swamp sets, beach; and whether the
  pillar layer is saved with a map (needed for frozen water to survive a reload).
