-- ============================================================================
-- REGION REGISTRY
-- The GPU draws "regions" of a texture.  A region is defined ONCE (texture,
-- slot number, pixel bounds, hot spot) and then just selected by number.
-- The numbers and bounds come from regions_gen.lua, which tools/gen_sprites.py
-- writes together with the sprite sheet, so the two can never drift apart.
--
-- IMPORTANT: the GPU takes the hot spot as a TEXTURE-ABSOLUTE coordinate.
-- Regions.define() therefore takes a region-RELATIVE hot spot and adds the
-- region's own top-left corner (see nostalgick's regions.lua for the long
-- story of what goes wrong otherwise).  The hot spot is the point that lands
-- on gpu.x / gpu.y, and the pivot for scaling and rotation.
-- ============================================================================

Regions = {}

function Regions.define(texture, region_id, minX, minY, maxX, maxY, rel_hotX, rel_hotY)
    ioports.gpu.texture = texture
    ioports.gpu.region = region_id
    ioports.gpu.minX = minX
    ioports.gpu.minY = minY
    ioports.gpu.maxX = maxX
    ioports.gpu.maxY = maxY
    ioports.gpu.hotX = minX + rel_hotX
    ioports.gpu.hotY = minY + rel_hotY
end
