"""Build the Food Empire skyline and project its facade silhouettes into UI units."""
import bpy
from pathlib import Path

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
for layer, heights in enumerate(((17,25,20,37,31,48,27,36,20,42,28,39,47,25,34,18),
                                 (9,14,18,12,23,17,12,19,28,14,18,10,24,16,12,8))):
    for i, h in enumerate(heights):
        x = i * 16 + 8
        bpy.ops.mesh.primitive_cube_add(location=(x, -layer * 12, h/2))
        block = bpy.context.object
        block.name = f"District_{layer}_{i}"
        block.dimensions = (16,10,h)
        if h >= 37:
            bpy.ops.mesh.primitive_cube_add(location=(x,0,h+2))
            bpy.context.object.dimensions = (9,8,4)
            bpy.ops.mesh.primitive_cube_add(location=(x,0,h+8))
            bpy.context.object.dimensions = (1,1,8)
bpy.context.view_layer.update()
for obj in scene.objects:
    x,y,z = obj.location
    w,_,h = obj.dimensions
    print("FACADE", round(x-w/2,1), round(z-h/2), round(w), round(h), int(y<0))
bpy.ops.wm.save_as_mainfile(filepath=str(Path(__file__).with_name("District.blend")))
