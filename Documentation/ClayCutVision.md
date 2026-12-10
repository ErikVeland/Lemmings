# The Clay Cut on Vision Pro

## Run the slice

1. Open the [ClayCutVision project](../Apps/ClayCutVision/ClayCutVision.xcodeproj/project.pbxproj) in Xcode.
2. Select the `ClayCutVision` scheme and your Vision Pro or visionOS simulator.
3. For a Vision Pro, set a development team under **Signing & Capabilities**.
4. Run the app. Choose **Play on Stand** or **Place on Table**.
5. Press **Play**, select **Digger**, then look at a lemming and pinch.
6. If the target picker opens, select the intended lemming and press **Assign**.
7. Press **Play** again to continue from the picker.

The stand is a movable volume. The table view uses mixed immersion and a
horizontal table anchor. The dock keeps pause, frame stepping, rewind, and
retry available alongside the rescue count. Use **Targets** to find a lemming
without relying on the spatial hit target. Use **Options** to save, mute,
resize or turn the stage. **Resume Saved Run** restores the native checkpoint.

## Source and build

The slice uses the original Workshop puzzle and the shared Classic session.
The meshes read the engine's terrain mask and replace the affected chunks
when the engine cuts the clay. The wool, coat and boot motion follow the
engine's actor position and animation frame. Lighting and clay crumbs belong
to the RealityKit scene. The slice uses its own bundle identifier and its own
`_vision-clay-cut` save profile.

The [surface atlas](../Tools/DioramaArt/ArtSources/ClayCutSurfaceAtlas.jpg) came
from the built-in image generator. The tabletop concept guided four square
material swatches of terracotta, moss, indigo twill and olive wool. The
[material bake](../Tools/DioramaArt/prepare_clay_cut.py) writes the repeating
colour, normal and roughness maps. The app also uses the Workshop's existing
cotton, leather and stone textures with a new colour grade.

<details>
<summary>Surface atlas prompt</summary>

> Create a NEW original physically based texture swatch sheet for a real-time 3D tabletop miniature, inspired solely by the materials in the reference. Do not draw the composition or any object or character. Exact square 1:1 image, perfectly edge-to-edge 2 by 2 equal square quadrants with straight joins exactly at x=50% and y=50%; no gutters, no borders or labels. Within each square, an orthographic straight-down uniformly lit, near-flat photogrammetry albedo sample, no cast shadows, no dramatic directional lighting or hot glints, no lens blur, excellent fine organic detail at multiple scales. Top left: chipped terracotta / iron-rich red ochre clay with subdued warm burnt sienna, darker compressed pores, scattered very tiny heterogeneous fine aggregate, handmade dry matte mineral feel, moderate local detail, keep dominant brick clay. Top right: thick tiny matted forest moss cushion, natural dry warm olive green with some ochre/yellow tips and gaps of dark brown dirt, tiny felted micro-leaves, subdued natural hues, no lawn and no graphic long grass blades. Bottom left: densely woven washed dark indigo blue cotton twill denim, fine diagonal weave, softened irregular pale blue fibres and restrained fading, matte, no seams or stitches or clothing shape. Bottom right: olive drab wool roving from thick tiny commingled individual thin fibres, mainly warm dark moss olive and some dark brown threads, laid in gently parallel irregular grain left to right, no large braids or knitting stitches. The entire surface of each quadrant should fill the square with texture; low directional brightness gradients, consistent materials to crop and tile. This is raw diffuse color artwork for a game art pipeline, not a product photo and not a rendered scene.

</details>

The checked-in project comes from [project.yml](../Apps/ClayCutVision/project.yml).
If you add or remove a resource, regenerate it.

```sh
xcodegen generate --spec Apps/ClayCutVision/project.yml
```

## Check the slice

Run the focused Mac checks with the offscreen, muted defaults.

```sh
python3 Tools/UITestRunner/run.py swift test --filter 'Diorama|MobileDioramaWorkshop'
```

Capture the actual play scene after the Mac build. The tool uses a temporary
save folder and verifies the walk frames, live dig, rewind, reopen and rescue.
Add `--video` for a silent motion preview if FFmpeg is available.

```sh
bash Tools/ClayCutCapture/run.sh .build/clay-cut-preview
```

The reconstruction and render captures run on Mac. Verify table placement,
stereo appearance, spatial targeting, accessibility and frame timing on a
physical Vision Pro before using this slice as headset acceptance evidence.

See the [Classic diorama integration plan](ClassicDioramaIntegration.md).
