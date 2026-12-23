# The book of Book's own player

With **Player over Book › Book**, the page on the desktop closes into a hardback and the shut book is
the player. That book, its five desks and what lies on them are modelled, lit and filmed in
[Blender](https://www.blender.org) (5.3, Cycles) by the scripts here. The cloth is filmed in a middling
grey, so the app can bind the book in the album's cloth, with the album's cover on its front
(`BookFilm.swift`, `BookTable.swift`, `BookTable.metal`).

| File | What it does |
|---|---|
| `book.py` | The book, bound sheet by sheet, how it closes, and where the eye goes |
| `desks.py` | The five desks: wood, objects and light |
| `print.swift` | The small print on its pages, from the app's own invented prose |
| `pack.py` | What Blender rendered, as two reels and a still in `Sources/Resources/Book` |

    B="/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup"
    swift print.swift ../../Sources/UI/StageLayouts/BookLayout.swift /tmp/print1.png 0
    swift print.swift ../../Sources/UI/StageLayouts/BookLayout.swift /tmp/print2.png 13
    export BOOK_PRINT=/tmp/print.png BOOK_WOODS=/tmp/woods BOOK_MODELS=/tmp/models
    $B -P book.py -- film ember /tmp/ember/ 0 204 1 2592 40        # and night, grove, rose, noir: some 14 minutes each on an M5 Pro
    $B -P book.py -- film ember /tmp/rest-ember- 204 204 1 4160 160
    $B -P pack.py -- ember /tmp/ember /tmp/rest-ember-204.exr ../../Sources/Resources/Book
    $B -P book.py -- path /tmp/path.json                           # rounded, this is BookFilm.json

Everything comes from [Poly Haven](https://polyhaven.com) (CC0) and is listed in
`THIRD_PARTY_NOTICES.md`. `BOOK_WOODS` holds each wood's `Diffuse`, `Rough` and `nor_gl` pictures (4K, JPEG),
named `dark_wood_Diffuse.jpg` and so on; `BOOK_MODELS` a folder for each model with its 2K glTF, such as
`tea_set_01/tea_set_01.gltf`. Two of the camera's textures have the maker's name painted
over in the colour round it: at 2048 across, 470 x 192 from (1272, 1164) of `Camera_01_body_diff_2k.jpg` and 1240 x 60
from (0, 414) of `Camera_01_lens_body_diff_2k.jpg`. `pack.py` needs [FFmpeg](https://ffmpeg.org) with x265.

One unit in the scene is 100 points on the stage. Objects keep clear of the open book (x -6.3 to 2.2,
y -3 to 3). The film's last frame has the cover on the player's card to a hundredth of a point:
the tests check it, so render the films again after any change to the camera or the book's size.
