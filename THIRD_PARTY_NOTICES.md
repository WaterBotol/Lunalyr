# Attribution and third-party components

This is an unofficial modification of AkkiCode06/verso, pinned in UPSTREAM.json. Its original GPLv3 plus Commons Clause licence is retained unchanged in LICENSE and bundled as Verso-LICENSE.txt.

The updater uses [Sparkle 2.10.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.10.0), resolved by Swift Package Manager. Sparkle is distributed under the MIT licence and includes components under their own licences. The complete licence file from that exact tag is bundled as Sources/Resources/Sparkle-LICENSE.txt. See [the upstream licence](https://github.com/sparkle-project/Sparkle/blob/2.10.0/LICENSE).

The dedicated native visualisers reuse [Synesthia](https://github.com/jonjaques/synesthia), copyright (c) 2026 Jon Jaques, under the MIT licence. The pinned commit is 05144bf0f03eea5cc4af8135e9d71553f1ac9202. Its audio analyser, uniform layout, Aurora/Spectrum Tunnel shaders and GPU resolution helpers are adapted for Lunalyr. The full notice is bundled as Sources/Resources/Synesthia-LICENSE.txt; [the adaptation manifest](ThirdParty/Synesthia/SOURCE.md) records source files and local changes. No Synesthia branding, icons or demo music is included.

No source code from VoxelWall, VoxelVerse or Lyrimuse has been incorporated. The reference clip is not distributed. The local Lyrimuse bridge reads exported file formats; it does not bundle those services or their lyric databases.

Fosfora Aurora adapts [Fosfora](https://github.com/kevinraymond/fosfora)'s Aurora shader, copyright (c) 2025-2026 Kevin Raymond, under its MIT licence option. Pinned commit: 2e85d3babca5b7f27426e211e58fe3c831fb667f. The original WGSL, descriptor and [adaptation manifest](ThirdParty/Fosfora/SOURCE.md) are retained. The complete notice is bundled as Sources/Resources/Fosfora-LICENSE.txt. No Fosfora engine, branding, demo footage or audio is included.

## Yams

Yams 6.2.2 by JP Sim and contributors (MIT) parses LRCLIB's Lyricsfile YAML, including word timestamps. The package includes libyaml under MIT. Complete notices are bundled in Resources/Yams-LICENSE.txt and Resources/libyaml-LICENSE.txt.

## Wavefield

Wavefield and Wavefield Sphere adapt [Wavefield](https://github.com/niko-dellic/wavefield)'s Default preset, modal audio mapping and field shader, copyright (c) 2026 Niko Dellic, under MIT. Pinned commit: 3858a657190ebd09bee704caa094e7e1fd3c6cc2. The [adaptation manifest](ThirdParty/Wavefield/SOURCE.md) records the specific sources and local changes. The full notice is bundled as Sources/Resources/Wavefield-LICENSE.txt.

Wavefield Original bundles the pinned upstream WebGL engine and stock presets. Its Three.js (MIT) and postprocessing (zlib) dependency notices are bundled as Sources/Resources/Wavefield-Web-Dependencies-LICENSE.txt.

## Wavecore

Wavecore bundles Dinesh Kadavakuduru's original WebGL scene and audio mapping under MIT. Its MIT notice, the Ashima Arts and Stefan Gustavson simplex notice, and the WebGL dependency notices are bundled. See [Wavecore source and licences](ThirdParty/Wavecore/SOURCE.md).

## Cymatic Light 3D

Light 3D bundles Corey Epstein's MIT-licensed Cymatic preset and its renderer. See the [source and licence](ThirdParty/Cymatic/SOURCE.md).

## SCNet

Learning a song's tune uses [SCNet](https://github.com/starrytong/SCNet), a music source separation model by Weinan Tong et al., copyright (c) 2024 starrytong, under MIT, in a [Core ML conversion](https://huggingface.co/simopa71/preso-stems). The notice is bundled as Sources/Resources/SCNet-LICENSE.txt. See the [source record](ThirdParty/SCNet/SOURCE.md), which also says what it was trained on.

## SwiftF0

Learning a song's tune hears the pitch of SCNet's vocal with [SwiftF0](https://github.com/lars76/swift-f0), a pitch detection model by Lars Nieradzik, copyright (c) 2025-2026 Lars Nieradzik, under MIT. Its weights are bundled, converted to a raw file, as Sources/Resources/SwiftF0.weights, and the notice as Sources/Resources/SwiftF0-LICENSE.txt. See the [source record](ThirdParty/SwiftF0/SOURCE.md).

## Cheer pad sounds

Karaoke's Cheer pad plays four crowd recordings from [Freesound](https://freesound.org), each released under [Creative Commons 0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain, no attribution required; credited here as thanks). They were trimmed, faded, mixed to mono and levelled for Lunalyr, and are bundled in Sources/Resources as Cheer-Applause.m4a, Cheer-Cheer.m4a, Cheer-Laugh.m4a and Cheer-Wow.m4a.

- Applause: ["Applause"](https://freesound.org/people/Kubuzz/sounds/334941/) by Kubuzz.
- Cheer: ["Crowd Cheering Yahoo"](https://freesound.org/people/Kinoton/sounds/511788/) by Kinoton.
- Laugh: ["Crowd laughters & clap.wav"](https://freesound.org/people/deleted_user_2104797/sounds/346688/) by a since-deleted Freesound user.
- Wow: ["Crowd aah.wav"](https://freesound.org/people/deleted_user_2104797/sounds/324896/) by the same since-deleted Freesound user.

## Picture card photographs

Text messages' picture cards use one NASA image and three photographs, resized and recompressed:

- Moon: [Moon Phase and Libration](https://svs.gsfc.nasa.gov/5587), NASA's Scientific Visualization Studio (data from Lunar Reconnaissance Orbiter). NASA does not endorse Lunalyr.
- Snow: ["Falling snow in a forest (Unsplash)"](https://commons.wikimedia.org/wiki/File:Falling_snow_in_a_forest_(Unsplash).jpg), Wikimedia Commons, Creative Commons 0.
- Fire: ["Bonfire flames (Unsplash)"](https://commons.wikimedia.org/wiki/File:Bonfire_flames_(Unsplash).jpg), Wikimedia Commons, Creative Commons 0.
- Birthday: ["Happy birthday candles (Unsplash)"](https://commons.wikimedia.org/wiki/File:Happy_birthday_candles_(Unsplash).jpg), by Stephanie McCabe, Wikimedia Commons, Creative Commons 0.

Views from above are loaded from Apple Maps while a song plays and are not part of the app.

## Book paper

The Book layout's paper grain is made from ["Paper001"](https://ambientcg.com/view?id=Paper001) by [ambientCG](https://ambientcg.com), released under [Creative Commons CC0 1.0](https://docs.ambientcg.com/license/) (public domain; credited here as thanks): the 2K colour map, cropped, turned to grey and its contrast stretched. The notice is bundled as Sources/Resources/Book/BookPaper-LICENSE.txt.

## Book desks

The five desks under Book's own player are rendered with wood textures and objects by [Poly Haven](https://polyhaven.com), released under [Creative Commons CC0 1.0](https://polyhaven.com/license) (public domain; credited here as thanks). Woods: ["Dark Wood"](https://polyhaven.com/a/dark_wood), ["Rosewood Veneer 1"](https://polyhaven.com/a/rosewood_veneer1), ["Oak Veneer 01"](https://polyhaven.com/a/oak_veneer_01) and ["Wood Table 001"](https://polyhaven.com/a/wood_table_001). Objects: ["Tea Set 01"](https://polyhaven.com/a/tea_set_01), ["Round Spectacles"](https://polyhaven.com/a/round_spectacles), ["Stationery Supplies"](https://polyhaven.com/a/stationery_supplies), ["Office Notepads"](https://polyhaven.com/a/office_notepads), ["Postcard Set 01"](https://polyhaven.com/a/postcard_set_01), ["Vintage Pocket Watch"](https://polyhaven.com/a/vintage_pocket_watch), ["Book Encyclopedia Set 01"](https://polyhaven.com/a/book_encyclopedia_set_01), ["Potted Plant 04"](https://polyhaven.com/a/potted_plant_04), ["Lantern 01"](https://polyhaven.com/a/Lantern_01), ["Chandelier 02"](https://polyhaven.com/a/Chandelier_02) (one shade of it), ["Desk Lamp Arm 01"](https://polyhaven.com/a/desk_lamp_arm_01), ["Portable Cassette Player"](https://polyhaven.com/a/portable_cassette_player), ["Camera 01"](https://polyhaven.com/a/Camera_01), ["Industrial Pipe Lamp"](https://polyhaven.com/a/industrial_pipe_lamp). The book on them is Lunalyr's own model, rendered in [Blender](https://www.blender.org) (Tools/book-player). The notice is bundled as Sources/Resources/Book/BookDesk-LICENSE.txt.
