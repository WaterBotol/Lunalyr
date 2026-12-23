# The book of Book's own player

With **Player over Book › Book**, the page on the desktop closes into a hardback and the shut book is
the player. That book is modelled, lit and filmed in [Blender](https://www.blender.org) (5.3, Cycles) by the
script here; nothing in it is drawn by hand. It is filmed over nothing, in a middling grey, so the
app can lay it on the album's desk, in the album's cloth, with the album's cover on its front
(`BookFilm.swift`, `BookTable.swift`, `BookTable.metal`).

| File | What it does |
|---|---|
| `book.py` | The scene: a book bound sheet by sheet, how it closes, where the eye goes, the light, the desks |
| `print.swift` | The small print on its pages, from the app's own invented prose |
| `pack.py` | What Blender rendered, as the two reels and the pictures in `Sources/Resources/Book` |

    B="/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup"
    swift print.swift ../../Sources/UI/StageLayouts/BookLayout.swift /tmp/print1.png 0
    swift print.swift ../../Sources/UI/StageLayouts/BookLayout.swift /tmp/print2.png 13
    export BOOK_PRINT=/tmp/print.png
    $B -P book.py -- book /tmp/film/ 0 204 1 2592 40        # about 12 minutes on an M5 Pro
    $B -P book.py -- still /tmp/shut 2280 160
    $B -P book.py -- desk /tmp/desk-ember ember 4760 96 WOODS   # and night, grove, rose, noir
    $B -P book.py -- path /tmp/path.json                    # rounded, this is BookFilm.json
    $B -P pack.py -- /tmp/film /tmp/shut.exr /tmp/desk- ../../Sources/Resources/Book

`WOODS` holds the `Diffuse`, `Rough` and `nor_gl` pictures (4K, JPEG) of Poly Haven's
[`dark_wood`](https://polyhaven.com/a/dark_wood), [`rosewood_veneer1`](https://polyhaven.com/a/rosewood_veneer1),
[`oak_veneer_01`](https://polyhaven.com/a/oak_veneer_01) and [`wood_table_001`](https://polyhaven.com/a/wood_table_001) (CC0), named
`dark_wood_Diffuse.jpg` and so on. `pack.py` needs [FFmpeg](https://ffmpeg.org) with x265.

One unit in the scene is 100 points on the stage. The film's last frame has the cover on the player's
card to a hundredth of a point: `BookShot` in the tests checks it, so render the film again after any
change to the camera or the book's size.
