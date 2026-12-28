# Changelog

All notable changes to Lunalyr are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Each release has a marketing version (`0.5.0`) and an increasing build number (`18`).

Lunalyr is a fork of [Verso](https://github.com/AkkiCode06/verso) at upstream commit `9354e2f6703fda43e819284563c257e9bb4b07f8`. The original licence is unchanged. The [upstream modification record](docs/upstream/MODIFICATIONS.md) lists files changed in early versions, and [docs/VALIDATION.md](docs/VALIDATION.md) holds the test evidence for each release.

## [Unreleased]

<!--
Add entries for merged, unreleased work here under Added, Changed, Deprecated,
Removed, Fixed or Security. Several branches may add entries at the same time.
When merging, keep every entry and combine duplicate headings.
-->

## [2.6.0] - 2026-12-28

Twenty-three new wallpapers, sixteen new layouts of moving type, mixes whose layouts take turns within a song, introductions, Lunalyr as just a wallpaper, and far less work for your Mac. The Windows app comes out with it, as the same version.

### Added

- **New wallpapers.** They are made around one thing you can name, in the light of its own lamps, and you can follow the song in them with the sound off.
  - **Thunderstorm**: a lone tree on a hill under a huge storm cloud. Every kick is lightning inside it that lights the whole field, but never more than three times a second, however fast the song.
  - **Phone Box**: an empty phone box on a country road at night, its receiver off the hook, its lamp singing in the rain.
  - **Projector**: an old film projector in an empty cinema throws your song over the seats as bands of light, in smoke and dust.
  - **Campfire**: a fire by a lake at night, a tent with a lantern in it, pines, stars, mist and fireflies; each tongue of flame is a part of the song.
  - **Balloon Night**: hot-air balloons drift over a misty valley on the wind, and the music fires their burners: the kick the large one, the snare the next, and each of the small ones its own notes.
  - **Lanterns**: candle-lit paper lanterns on a black river, where every beat floats away upstream from one lantern to the next.
  - **Ferris Wheel**: a fair in the rain: a wheel whose spokes are the notes, behind it stalls, a circus tent, a carousel and other rides glowing in the mist, and all of it once more in the wet ground.
  - **Piano**: an open grand piano that plays along by itself, key by key and string by string.
  - **Speakers**: a stack of loudspeakers in a dark, smoky room. Its cones really move with the music, low notes at the bottom and high ones at the top.
  - **Music Box**: brass, steel and dust from very close. Its comb plays along, and the pins on its cylinder are your song.
  - **Valves**: an old valve amplifier in a dark room, each valve glowing with its own range of notes.
  - **Tape**: a studio tape machine whose reels turn, its needles swinging with the song.
  - **Pin Screen**: tens of thousands of steel pins that the music presses out from behind, under two lamps in the cover’s colours.
  - **Soap Bubble**: one large bubble adrift in a dark room, the room mirrored in it, its colours those of a real soap film bent towards the cover’s.
- **Light around the screen.** A thin line in the song’s colours along the edges of every display, over your windows, while music plays. It never takes a click and stays out of full-screen apps. Off until you turn it on: Settings › App › **Light around the screen**.
- **Wallpaper only.** Lunalyr as just a live wallpaper: Settings › App › **Wallpaper only**. No lyrics and no music app followed. The background moves to whatever your Mac is playing, which macOS asks about once; switch **Move to the music** off and it drifts by itself. It has colours of its own, eight sets or **Follow the day**, and runs at 30 frames a second to save power. Turn it off and everything is as you had it. A new install is asked first: lyrics, or just wallpapers.
- **Set up listen along from the app.** Settings › App › **Set up…** puts the relay on your own free Cloudflare account: make a key there, paste it, and Lunalyr does the rest and fills in the address. The key is used once and never saved. **Update Relay…** does the same again when there is a newer one.
- **Mixes: layouts that take turns within a song.** Settings › Look › **Ready-made** now offers twelve of them. A mix finds the verses and the chorus from the words, gives each its own layouts, small and quiet for a verse and as large as the screen for a chorus, and goes on to a new part with a push, a fall, a turn or a flight straight through; inside a part one layout gives way to the next quietly, and the change is over before the voice is back. Each has about ten, a song gets nearly all of them, none stays for more than two or three lines, and two songs of one mix do not go alike. A chorus looks the same each time it comes back.
  - **Matched to the song** picks the mix by genre. Where your player names no genre, as Spotify and browsers do not, Lunalyr asks Apple’s public song search once per song; no account is needed. Where the genre is only “Alternative”, which can be anything, it goes by the artist’s own styles from MusicBrainz, so that dream pop is not set like grunge.
  - Each mix has two typefaces of its own, so all of it looks like one design: **Headliner** (rock), **Showtime** (pop), **Club** (electronic), **Block** (hip-hop), **After Hours** (R&B, soul and jazz) and **Daydream** (acoustic and classical). Your own font goes before them.
  - In between are pages only mixes have, thirteen of them, each with a movement of its own under a camera that reads along: an arch is a great wheel that turns to each word, a wave is a rope every word sends a ripple down, words tumble down a stair, stamp themselves into a pyramid, fall through the line and knock it aside, or run along a slant with the line rushing by behind. A word that two lines share flies from the one to the other, and action words play there too.
  - **Dynamic** has sixty arrangements and picks one for every line by the part of the song it is in. Some verses are one long path that the view rides along with the singer; others keep to one side of the screen, then the other. What leads into a chorus is set in the middle, and a chorus has the whole screen. Words show just as they are sung, and your wallpaper is never covered.
  - **Cutaways** goes to another little scene with every line: the stops of a metro line, a viewfinder, a list being ticked off, a search field, a film’s countdown, or one huge word with the others stuck on it.
  - **Print Shop** covers the wallpaper with paper, ink and paint in the album’s colours, one sheet laid over the next.
  - **Elbow Room** is Swell, Squeeze, Dive and Rise as one: letters that grow, stretch and come at you.
  - **Fresh Paint** is Shear, Register, Pour and Both Ways as one: wood letters cut, inked and painted.
  - **Every Line** has a layout of its own for each line of a song, sixteen in all: calm in a verse, loud in a chorus.
  - A mix changes the layouts and nothing else. The ready-made looks there were before stay with whoever uses one.
- **Romanised words and backing vocals belong to the layout.** Every layout but Book and Text messages now sets them in its own way, in place of a caption and a row at the foot: in Shear the romanisation runs through the cut in the words, in Spill the letters lie in a heap and jump with the bass.
- **Every song has an introduction, on every wallpaper.** It opens on its cover, large, with the title, artist and album beside it, over the cover itself, huge and out of focus; about three seconds in, the cover becomes a window on to your wallpaper, already in the new album’s colours, and opens out to the edges of the screen. A music video waits until it has caught up with the song behind it. Where singing starts at once, the words have the middle from the first one, and the wallpaper opens out of the small cover in the corner instead. Book keeps its own title page. Switch it off under Settings › Look › **Start each song with**. Where the singing starts early it is shorter, and still opens out in full.
- **A second introduction: the song’s title**, large and glowing in the cover’s colour over your wallpaper until the singing starts. Choose it under Settings › Look › **Start each song with**. The last song’s words fade out first, and a song that sings at once goes straight to its words.
- **Set how fast a layout moves**, from half to double speed: Settings › Advanced › Word effects. Every layout, every mix and every word entrance keeps its own speed. Words still land as they are sung.
- **Dynamic’s words glow** in the cover’s colour while they are sung, and come in more ways, along its paths too.

### Changed

- **Instrumental breaks are three small dots, and a line of the song.** The layout brings them on, fills them with the song’s colour and goes on to the next line as it does with words, at a small size. How they move while they wait is each layout’s own: in Heavy they are lifted and dropped, in Fine Print they flatten to a line, in Strobe they blink. Book and Text messages keep their own breaks.
- **Torque, Scattered and Dynamic go from line to line in a way of their own.** Torque’s column is wrung round row after row before the voice comes in, Scattered’s words fly apart, and Dynamic’s pages leave as the next is about to begin, with no empty moment in between.
- **Grey covers have far less colour in their words**, but still some.
- **Colours of the words that go together, whatever the cover.** Album drift and Sung sweep take one colour of the cover and a neighbour of it, light and soft, and the word a line is about has the strongest of them; the tiles behind words are of the same set. Before, a cover of many colours could put pink, green and yellow side by side. Your own colours stay exactly as you picked them.
- **Blocks shows the song.** Low notes rise at the left and high ones at the right, in order, where every clump used to follow a sound of its own. It stands in the light of one low sun, and every column throws a real shadow over its neighbours.
- **Lunalyr no longer slows the Mac down the longer it runs.** macOS set timers for its drawing surfaces that never ended, and each one led to more: thousands an hour while lyrics moved, and two a second even under a paused song. A song’s lyrics are now drawn in one surface that lasts, a paused song is not drawn again until something changes, and a small hidden window keeps macOS from setting the timers at all. Most layouts take 10 to 40 % less energy.
- **Wallpapers keep their picture in the quiet parts of a song.** Ferro, Soap Bubble, Pin Screen, Projector, Speakers, Piano, Music Box and Thunderstorm sank into the dark between two notes; now what they show can always be seen, and the music still stands out as plainly. Music Box is brass whatever the cover, with the cover’s colours as the lights that glance off it.
- **Wallpapers hear the voice and the bass far better.** They used to follow a slow estimate of each instrument; now they follow the notes themselves, with the gaps between them. Nebula, Misty Lake, Ferro, Promenade, Waves, Tape, Speakers, Moonlit Sea, Satin and Wet Crossing look as they did and move with the song much more plainly.
- **Misty Lake is later in the evening.** The last light comes through one gap in the cloud behind the ridge, and the beat opens it; the shore in front lies in the dark.
- **Satin, Waves and Metal Wall can be followed by eye.** The folds, the swell and the plates rise where their notes play, low ones at one side and high ones at the other, and sink again between them. In a loud song everything used to stand high all the time.
- **Ferro is liquid metal** in the cover’s colours, not striped chrome: it stands in a pool of its own, mirrored in it, and its spikes are the notes, low ones at the left.
- **Promenade is darker and truer.** The lanterns light the trees and houses beside them, and a kick runs away from you down the strings of bulbs.
- **Wet Crossing shows the song in the wet road.** Every light is as loud as its part of the music all the time, not only at a hit.
- **Northern Lights takes its colours from the cover**, and its light falls on the grass, the tree tops and the tents below.
- **Seven title cards to pick from.** Classic is the one there was. New are **Player** (a dark card in the cover’s colour that shows how far the song is, like the Mac’s own), **Big cover**, **Headline** (as large as a poster), **Film** (in the middle, set wide), **One line** and **Small**. Settings › Look › Lyrics › **Song title** has a picture of each, with **Off**, **At the start** and **Always** above them. Every monitor has its own.
- **Automatic text backing sees a bright thing behind a single word**, a lit lantern, a flame, a lamp, where it went by the picture’s average. It comes and goes slowly, so a flash or a kick does not make it beat. (Settings › Typography › Readability.)
- **Crossword is read across and down, never up.** The figure used to turn with every word, which left the words before it running from the bottom to the top. Now it stays as it lies and the view glides along it, and a word with an apostrophe always goes across.
- **Words land and then hold still.** In Strobe, Shadow, Spill, Cutout and Hold a word is in its place sooner, what it leaves behind is gone sooner, and it then stands until the next one. In a fast song nothing changes: there the word before still gets its time.
- **A whip into the next verse or chorus.** In the bold layouts the old line is torn off to one side, smeared like a fast camera move, and the new one comes in from the other and stops dead. Headliner, Club and Block have it between their layouts too.
- **One word of each line has a colour of its own** in the bold layouts: the one the line is about, in a colour of the cover that the rest of the line does not use. The other words stay nearer one another in colour, and small ones such as “the” and “of” stand back. Colours you picked yourself are left as they are.
- **Six wallpapers have calmer surroundings.** In Projector, Phone Box, Ferro, Soap Bubble, Misty Lake and Music Box the walls, the fog, the pool and the sky answer the music far less, so that the beam, the lamp, the spikes and the comb stand out.
- **Easier to read where a lot is going on.** Strobe’s echoes and Spill’s heap stand further back from the word being sung, and Fine Print is stronger.
- **Highlight tiles land on words that matter.** In a mix of word entrances, a tile no longer falls on a “the” or a “that”.
- **Lyric Card** has everything in view: the shape and what to make are right under the picture, then layout, text size and background. What only a video has shows when you pick MP4.
- **Settings:** the picture on the Layout page keeps its size, with the layouts scrolling under it.
- **Smoother and much lighter, above all next to a fast monitor.** Everything drawn frame by frame, lyrics, previews, the player and the menu bar, was laid out again at every refresh of the fastest screen on your desk, however few frames it needed: 280 times a second beside a 280 Hz monitor, 120 on a MacBook Pro. It is drawn once a frame now, and every frame lasts equally long. The menu bar's panel no longer runs while it is closed.
- **Hide the menu bar really hides it, one screen at a time.** Lunalyr used to lay a moving copy of the wallpaper over the bar, which had to be drawn too. Now macOS’s own bar fades out on each screen with no windows open and back in when you point at the top edge, and nothing extra is drawn. With it goes the pale or dark band the cover could leave, and it works over videos, web pages and your own wallpaper as well.
- **Book is lighter still.** Its paper is read from a ready-made picture, not worked out for every pixel in every frame; the title's tag is drawn once, not over and over as it swings; and the smear of its moving camera takes less than a third of the work, and is a little more even.
- **A line ends on its last word.** Corner, Strobe, Crossword, Fine Print, Shadow, Squeeze and others showed the whole line once more after its last word. That word now stays until the next line takes over. Only Dive still stands back, because that is its way on to the next line.
- **More colour in the lyrics.** Sung sweep fills a line with several of the cover's colours, not two close ones, and a line runs through more of them in every layout but Book. Where all the words are of one colour, as in static white, the moving type layouts set the word being sung apart: the others step back into two quieter shades.
- **Wet Window, a new visualiser.** A town at night through a window in the rain, from a photograph. The town sways behind the drops and cars go by out of focus, headlight in front and tail light behind; every light out there is one part of the sound, half of them in the album’s colours. A snare shakes a drop loose, which runs down and leaves the glass clear behind it, and hi-hats glint in the drops that stay.
- **Northern Lights, a new visualiser** from a real photograph: two lit tents under an aurora that plays the song. The spectrum lies along its curtains, the bass folds them, a kick runs along their foot and a snare sends up rays; stars glint with the hi-hats, and the tents glow with the voice.
- **Misty Lake, a new visualiser** from a real photograph: a hillside village at dusk, fog lying between its rows of trees and houses, ridges coming and going behind, all of it mirrored in the lake. The houses’ own windows are lit from the rooms behind them, more of them the fuller the song gets; a kick rings the water, a snare is a gust over the lake, and the voice lights the cloud from inside.
- **Moonlit Sea, a new visualiser** from a real photograph: the open sea at night, waves coming in and thousands of glints on them, each with its own moment. The bass is the swell, a kick a bright wave, a snare a gust of wind, and the voice widens the path of the moon.
- **Promenade, a new visualiser** from a real photograph: an avenue of plane trees at night after rain. Its strings of bulbs are the spectrum, each a moment earlier the further off it hangs; a kick runs down the lanterns pair by pair, the voice lights the trees, a snare drops rain, and every lamp is mirrored in the wet stone.
- **Wet Crossing, a new visualiser** from a real photograph: a tram crossing on a rainy night. Every lamp and its reflection in the road is a sound of its own, the signals change one after another, a kick lights the headlamps and the road under them, a snare brings a gust of rain, and the bass ripples the water.
- **Your own font in every layout of moving type.** Choose an installed font or one of Google’s and all of them are set in it, in its heaviest cut. They used to keep their own type whatever you chose. Squeeze presses it flat, Swell fills its rows with it and Hold draws a held letter out, as they do with their own. A letter your font does not have comes from the system’s. Book and Text messages keep theirs.
- **Fluted Glass, Metal Wall and Satin, three more visualisers**, all in the album’s colours. Fluted Glass is coloured light behind ribbed glass, climbing as high as each part of the sound is loud. Metal Wall is thousands of small plates swinging in the wind, and every part of the sound is a wind of its own. Satin is heavy cloth: its big folds swell with each part of the sound, a kick pushes up from underneath, and the shine follows the voice.
- **Wallpapers go on moving with no song.** A few seconds after the music stops, every visualiser moves slowly by itself, as a live wallpaper does. Many used to lie flat, or all but still, until the next song.
- **No wallpaper is all grey, all white or all one colour.** A cover with next to no colour of its own gets a very light blue with aqua and lilac beside it, as light or as dark as the cover is; a cover of a single hue goes on to its neighbours. A cover with several colours is left as it is.
- **Every wallpaper fits very wide and vertical screens.** On 32:9 the lake keeps its water, the sea its sky, and Spectrum Tunnel reaches the sides. On a vertical screen Jellyfish, Ferro, Flock, Ripple and Wavefield Sphere are no longer cut off, and Misty Lake’s water reaches the foot.
- **Colour only and Line patterns are lighter.** They had the whole wallpaper worked out again sixty times a second, and used more power than the visualisers they are there to spare. They keep their own time now, at the pace they drift.
- **Your wallpaper stays on battery**, and everything moves at 30 frames a second. A new install used to swap the wallpaper for plain colour when unplugged, which saved nothing worth having while lyrics show. For 60 frames a second on battery too, turn off **Settings › App › Save battery when unplugged**. If you chose what happens **On battery**, your choice stays.
- **Low Power Mode keeps your wallpaper too**, at 30 frames a second and with fewer pixels. It used to put Line patterns there, which took more power, not less. A music video still gives way to plain colour.
- **No more hitch every few seconds in a new song.** Learning a song's tune for karaoke works on the graphics chip, and made frames late; it now waits for a break in the singing.
- **Desktop player: the right cover, sooner.** A song shows its own album cover or none, never another album's first. The cover stays put within an album, and a song you have played before has it at once (the last 400 covers are kept on this Mac).
- **Visualisers hear the music properly.** A singer holding a note plainly was taken for a chord, so nothing moved with the voice; a kick set off what belongs to the snare and the bass as well. The voice, the tune's own pitch, kicks, snares, the bass line and the other notes are now told apart, and every visualiser uses them.
- **Star Trails: each sound does one thing.** The two ships fly as before, and the tune and the bass bend their paths. A kick rushes the stars forward and sends light down the trails, a snare is lightning in the clouds, hi-hats glitter over the whole sky, and each note has stars of its own.
- **Ridges is smooth.** Its lines, its hills and the tune in the sky are flowing curves in place of short straight pieces, and still move with every beat.
- **Jellyfish plays the song.** Every kick is a stroke they all swim by. The big one carries the whole spectrum up its bell and down its threads as light, two rise and fall with the voice, a snare lights the small ones far off and hi-hats glint in the plankton. For half the graphics time.
- **Blocks is a small planet of columns.** Solid blocks with a little stone in them stand on the curve of a huge ball, which leaves one corner of the sky empty. It starts flat and rises with the music, every column by its own amount, in the album's colours. No more ripples or blocks lighting up at random, and it takes less than half the graphics time.
- **Pulse, Ripple and Paper: each sound its own movement.** In Pulse a kick swells the ball, a snare runs over it, hi-hats throw single dots off it and the voice is a hill that climbs with the tune. In Ripple a kick is a stone, a snare a splash, hi-hats rain and the voice a rise in the water. In Paper the bass and the voice open hollows of their own.
- **Flock is a real murmuration.** Tens of thousands of starlings in a folding sheet, over a lake at dusk from a real photograph, in the album’s colours. Nothing in it is still: the water mirrors the trees and the birds and shivers with the spectrum, reeds and treetops sway with the bass, mist and thin cloud drift, and fireflies wink with the hi-hats. A kick sends a wave through them, a snare parts them, and the tune takes them up and down.
- **Sixteen new layouts of moving type**, under Moving type in the layout menu. They are left out of Custom Mix until you add them, bring their own type unless you choose an installed font or one of Google’s, and play the action words that suit them. They take the lyric colours you have chosen; the wallpaper stays as it is behind them. Only Pour paints the screen, in the cover’s colours or your own custom ones.
  - **Swell:** the line is one block; the word being sung takes the room, tall and black, and the others give it up.
  - **Squeeze:** the whole line across the screen in letters as tall as it; the word being sung opens like an accordion and presses the others flat.
  - **Heavy:** a tower of heavy words that hops and comes down on every new row.
  - **Dive:** a camera flies close over a page of huge words and goes through a letter into the next line.
  - **Rise:** the words lie flat like print on a page, and each stands up as solid blocks as it is sung.
  - **Corner:** words lie on the floor of a room and fold up into its corner as they are sung.
  - **Strobe:** each word swings in on an arc, leaves itself behind like a strobe photograph, and gathers itself up as it lands.
  - **Fine Print:** each big word is made of the whole line in tiny type.
  - **Shadow:** each word stands in the light, and the shadow at its feet gets up as the next word.
  - **Crossword:** the line builds itself like a crossword, each word crossing any word already there, every letter upright.
  - **Both Ways:** solid letters cut to read two ways: each turns a quarter and has become a letter of the next word.
  - **Shear:** words are cut into bands that slide past one another and agree only on the one being sung.
  - **Pour:** thick paint in the album’s colours pours down the screen, and the words are what it leaves behind.
  - **Spill:** each word drops in, and its letters fall into a heap that grows until the line ends.
  - **Register:** each word is printed in three inks that slide together.
  - **Slant:** the line runs uphill across the screen, and faint rows of it slide past on either side.
- **Light Trails: people live in that city now, and the music drives its road.** With nothing playing, or a song paused, it rests softly lit, its road still running slowly. The whole skyline is the spectrum, its floors leaping and falling with the song; a snare switches on a scatter of rooms, hi-hats single ones, and the tune glides up and down the neon. Every room has its own light, with its own lamp, curtains and colour, some bright and most dim, and only one in four is in the album’s colours: the walls are dark, and strong colour is kept for a few things. On the road each bundle of streaks glows with its part of the spectrum, and that light comes on at one end and runs off at the other, one way on each side: it never draws back. The low notes push on the side that comes towards you, the voice and the snare the side that goes away. The city has depth: a round tower whose floors and windows bend round it, a nearer one beside it with larger ones, haze over what is far, and near buildings that pass slowly over the far ones. The street lamps are small warm lights, and a black and white cover gives the city a very light blue.
- **A new install starts on a better look.** Book lyrics over Star Trails, a stronger beat, the menu bar out of the way while no window is open and the sung line in it, the framed player, and softer music videos for whoever turns them on. Nothing changes for anyone who already has Lunalyr.
- **A shorter welcome.** Five steps in place of seven: what Lunalyr does, everything macOS will ask on one page, a look to start with, your song on Discord, and where to find Lunalyr in the menu bar.
- **One page for permissions.** Your music app is the only one needed. System audio, browsers and the microphone are optional, each with its own button, and nothing optional is asked unless you press it.
- **A plain guide.** Eighteen short pages named after what you want to do, such as “Fix early or late lyrics” and “Use less battery”, each with a button to the right place in Settings.
- **Desktop player: every skip has its animation.** The cards now fly for any change of song while the player shows: its buttons, the menu bar, media keys or the music app, not only a swipe.
- **Sung words hold still.** Letters no longer sway while a note is held, settled words no longer drift, and a word landing hardly nudges the ones beside it.

### Removed

- **Full power when plugged in.** Lyrics move at the frame rate you choose, up to 60 a second, plugged in or not, and effects are drawn at their usual size. It made a Mac work far harder in some layouts for a difference few would notice.
- **Four layouts are gone: Portal, Echo, Mosaic and Fable.** If you used one, Lunalyr moves you to the nearest that stays: Portal to Carousel, Echo to Scattered, Mosaic to Cutout and Fable to Spoken, with your entrance kept. Custom Mix simply leaves them out.

### Fixed

- **Lunalyr no longer grows with every new wallpaper.** The pictures of each scene that had been shown stayed in memory until a display was unplugged; now only what is on a screen and the one before it are kept, and in about half the space on Apple chips from the M2 on.
- **Both Ways could show a wrong letter** between two lines after many hours of songs.
- **Words on tiles keep them when an instrumental begins** in a mix.
- **A title card that stays for the whole song** is there as well when Lunalyr starts under a song that is paused in the middle.
- **Book floats on a card.** As floating lyrics it was a sheet of paper across the whole screen, its heading cut in half; now it is a small card, and the title stays in the title's own window.
- **Translations can be read** with colours that fill in as a word is sung. They took the grey of a word still waiting, and stayed that dim.
- **Words keep off the song's title** in Spoken, Cutout and Torque too, when the title stays in the corner. The next word used to wait on top of it.
- **Torque's sung words are solid.** They were a little see-through, which showed as a pale rim along the top of each letter.
- **Songs timed line by line:** the next line comes on as the last one leaves, in every layout that turns from line to line. The stage used to stand empty for a moment.
- **Swipes on the desktop player work the first time.** Swiping up or down moves the cards every time, in both directions. Every two seconds the player forgot the songs either side of the one playing, so a swipe skipped but nothing moved. The next cover is there sooner too, and a second swipe before the first is answered no longer brings the old card back.
- **Torque: a word lands once.** With an entrance of your own choosing, a second landing played on top of it, and the word sprang past its size and shrank back.
- **Settings pages stay inside the window.** **Use my own title colours** pushed the page over its preview and out of the window. Its three colours now have a row each, no page can grow wider than its room, and the App, Look and Wallpaper pages fit small windows too.
- **Smoother backgrounds, for less work.** A moving background no longer has the whole desktop worked out again for every frame of it, on every display. It keeps its own time, and the lyrics theirs.
- **English words under a Japanese song.** Some albums, such as YOASOBI’s THE BOOK 2, have another number in Apple’s catalogue in Japan, so a song’s original title was not found there and the lyrics of its English version could be shown. Such songs are looked up again the next time they play.
- **Half the drawing while nothing plays.** A visualiser with nothing to move to, because the music is paused or nothing is playing, is drawn 30 times a second rather than 60. It moves slowly then, and takes up its full rate with the first sound.
- **Visualisers no longer stutter behind the lyrics.** The light round the song title was worked out again by macOS for every frame of a moving wallpaper, and on a Retina display the whole screen missed one refresh in five. It is drawn once now, and looks the same.
- **Lighter lyrics.** A song with credits had them worked out again for every frame, opening a dictionary each time for Japanese ones; the song title card was measured and laid out afresh sixty times a second or more while it stood still. Both are done once now.
- **VoiceOver can press the pictures in Settings.** Layouts, backgrounds, typefaces, music video results, the player's cover and its queue were read out as buttons that did nothing.
- **Menu bar: the panel opens where you click it.** With two monitors it could lag, and open on the other one. It is ready beforehand now, and stands under the moon that was clicked.
- **A saved look shows itself.** Its picture is its own layout over its own background; one with a layout for each song looked the same as A mix.
- **Desktop player: the swipe is whole and smooth.** The card is no longer cut off on its way up, the next card is a whole card and not only its cover, and a busy moment in the app no longer holds the movement up.

## [2.5.0] - 2026-12-25

A simpler Settings, a new layout, five layouts redrawn, visualisers made of the sound itself, sixty-six kinds of action word, and a great deal of work on Book.

### Added

- **Carousel, a new layout.** The song is written round a slowly climbing drum. It is thrown on to each word as it’s sung, the letters leaning with the speed, and sung words pass faintly round the back; a whole verse is one unbroken turn. Choose it in Settings › Look › Lyrics. Custom Mix leaves it out until you add it.
- **Float only the song title.** Settings › App › **Song title only**: only the song title card floats, for the whole song, songs without lyrics included.
- **Desktop player: swipe for another song.** Two fingers up throw the card off the top, as in the iPhone's app switcher, and the next song comes forward from behind it. Two fingers down put it back in the stack, and the song before drops in from above. It follows your fingers, and goes back if you let go early.
- **Book: a tag with the song's title.** With **Song title › Whole song**, a thread lies down the page with a card tag at its end: the album cover printed across it, and the title and artist under it in the book's own ink. It hangs like a real card on a thread: left behind as the camera sets off, thrown on as it stops, then swinging until it settles. It replaces the title card there.
- **Three styles of desktop player.** Settings › App › **Player on the desktop**. **Automatic**, the choice to begin with, is Book over the Book layout and Framed over the others. **Standard** is the cover filling the card, as before. **Book** is bound in woven cloth in the album's colours, with gold foil stamped round it that answers the light as the pointer moves, an ornament over the title and book lettering. **Framed** shows the whole cover in a textured paper mount with a cut edge, with the song under it. All three are the same card, over every layout, with the same controls and swipes.
- **Book: a title page.** A song opens on a page of its own with its cover, title, artist, album and credits, in a fine printed border, the camera only just moving on it: the page is bare, the introduction burns in on it part by part, and then burns away as the prose burns in for the first line. Where one song ends on its introduction and the next opens on one, each part turns into the next song's. It stays eight seconds at most. A song that starts too soon ends with it. It takes the title card's place in Book.
- **Book: the introduction in a long instrumental too.** Where a song has an instrumental of some fifteen seconds or more, its longest one shows the title page again: the camera drifts off the last line and comes to rest, the page burns off, the cover, title, artist and credits burn in, and the page is back several seconds before the singing.
- **Full performance when plugged in.** Settings › App › **Full power when plugged in** gives Lunalyr more of your Mac while it is on mains power: lyrics move at up to 120 frames a second on displays that can show it, and GPU effects are drawn with about twice the pixels. On battery, or in Low Power Mode, it goes back to your usual choices at once. It is off until you turn it on.
- **Fifteen more action words.** *Rain* sends rings through the letters, or makes the ink run on a page; *cry* runs down; *smoke* drifts off; *wind* bends the letters like grass; *mirror* stands over still water; *drunk* sees double; *swing*, *climb*, *slam*, *wrote*, *sleep*, *heavy*, *backwards*, *seconds* and *closer* do as they say. Over a hundred new words and phrases set them off in English, and more in the other languages. All of them play in Book.
- **And ten more**, fifty in all. *Breathe* fills and empties; *cut* is one clean slice, and the top slides along it; *tear* rips along its length and hangs open; *stop* brakes, and the letters rock on their feet; *slow* leaves itself behind as slow motion does; in *crazy* the letters keep changing places; *lost* letters turn like a compass with no north; *alone*, every letter goes but one; in *follow* each takes the same loop after the one in front; *lock* rolls round like a combination lock and clicks home. A tear is still wept.
- **Sixteen more action words**, sixty-six in all. *Butterfly* beats its two halves like wings; *guitar* is plucked like a string; *louder* jumps like a level meter; *open* swings like a pair of doors; *dice* roll off and back; *balance* tips like a plank; *walk* goes left, right, left; *rocket* shakes on the pad, is gone straight up and sways down again; *awake* sits bolt upright; *ringing* rings; *blink* shuts to a lash line; *bottle* runs out and is filled again; *secret* is invisible ink, as in Messages, until it’s wiped; *rainbow* has every colour go through it; *searching* has a reading glass pass along it; *paper* folds. They come with some 160 words and phrases in English, and words in the eleven other languages. Many are everyday words, so where a line has another action word as well, that one plays. The actions there were have over seventy new words too (avalanche, volcano, iceberg, elevator, prison, goosebumps…).
- **Hide is on.** *Hide*, *hidden*, *burrow* and *underground* duck out of sight, peek up and come back.

### Changed

- **A simpler Settings.** Three places instead of nine pages. **Look** shows your wallpaper with four things to choose under it: ready-made looks, lyrics, background (every visualiser by its own picture) and text. **Surprise me** picks a layout, a background and a font at random, and Edit › Undo brings yours back. **This song** has a button for each thing that can be wrong with a song’s lyrics, with the lyrics beside it: click a line to play from there. **App** says where the lyrics show, in four pictures, and has one switch each for the rest. Nothing went: **Advanced** opens every full page as it was, with one search over every setting.
- **Eight new ready-made looks**: Bold, Window, Rolling, Cover cut, Evening, Loud, Carousel and Hall. The six there were are under Advanced.
- **Romanisations have a line of their own.** In every layout but Book, the romaji, pinyin or romanised Korean is one steady line under the lyric, in one place, faint until each word is sung and lit as the voice reaches it. It used to be a small label under every word, moving and tilting with it. In Text messages it is a second line in the bubble, as Messages shows a translation.
- **Backing vocals answer from one place.** They come in a smaller row under the lead, each word lit as it’s sung and held notes moving with the voice, instead of somewhere near the top or bottom. A line that is all backing vocals is set as the lead is. **Backing vocals animate like** is gone from Settings, as there is nothing left for it to choose.
- **Credits as in a film.** Small in a corner as the song begins, what someone did over their name, one at a time. Someone who did several things is named once, and a long list goes by in threes.
- **Spoken, Cutout and Fable, brought to life.** The voice now moves the letters of the word being sung, and a held note keeps them moving. In Spoken that word stands much larger, and each new one nudges the column above it, which leans back as it goes. In Cutout the pieces are uneven, jostle as they’re sung and rock as they’re pressed on. In Fable a landing word bounces its neighbours, and the page sways and turns over about its spine.
- **Mosaic, Portal, Hinge and Carousel follow the word settings.** With **Reveal sung words** on, a word shows only as it’s sung; with **Faint next-word preview**, the next one waits faintly in its place; and every entrance now plays in them, on the wheel, the drum and in the window. Fable shows the preview too.
- **Desktop player: Framed to begin with.** Player style › Automatic shows the framed cover, and Book’s own over the Book layout. A style you chose stays.
- **The next-word preview waits in its entrance.** The faint word stands where its entrance begins, dominoes half fallen, halves apart, letters strewn, and makes it from there. It used to stand in its final place.
- **Visualisers and GPU effects are one list, and the visualisers are made of the sound.** Each part of the spectrum is seen against its own last second or two, so it uses its whole range even in a song that is loud all the way through, and each instrument does something of its own: kicks strike, snares burst or scatter, hats glitter, the bass moves what is large, the voice is something bright that goes as high as the note, and chords set the light. Twelve of them, each in all of the album’s colours: **Pulse**, a ball of dots that swells with each part of the sound; **Ferro**, magnetic liquid; **Jellyfish**, which swim by themselves and light up with their instrument; **Flock**, starlings at dusk; **Blocks**, a floor in patches of colour that melt into each other; **Ridges**, **Ripple**, **Paper** and **Light Trails**, looking down into a neon city whose windows are the spectrum and whose traffic runs with the music; and **Nebula**, **Waves** and **Wormhole**. Everything moves as if it had weight: it swells and settles instead of jumping with the level, and a scene flows slowly through a quiet passage and fast through a chorus. The colours move from one part of the picture to another as the song goes on. A cover that is all one colour is fanned out into its neighbours, so no scene is a single colour. Whichever you had before is replaced by the nearest one.
- **The eight visualisers from before move more smoothly and go with the song.** Beats swell instead of snapping in, low notes move heavier than high ones, and a scene runs slower in a quiet passage and faster in a chorus. In **Star Trails** the stars are now the song's spectrum across the sky: a kick runs down the trails and lights the stars beside them, a snare a curtain of light that crosses it, and the stars are drawn out into streaks as the music fills up.
- **The menu bar line, word by word.** Each word waits faintly and lights up with a small hop as it’s sung, and a new line rolls in one word behind the other as the last one rolls away. It costs no more battery than before.
- **Echo, redrawn.** The phrase being sung is heard again over and under the line, row behind row into the distance. Each word lands on a row a beat after the one before, so it runs away as an echo does.
- **Word entrances, all redone.** Each now has an idea of its own, made by the word's letters: **Domino**, **Drop**, **Orbit**, **Unfold**, **Ribbon**, **Split**, **Slots**, **Magnet**, **Elastic**, **Fold**, **Deal** and **Ripple**. **Soft focus**, **Float up**, **Pop** and **Glide** stay as the smooth ones. Ribbon, Split, Fold and Deal take the places of Satin Ribbon, Split Ink, Cutout · Fold and Cutout · Slide. Torque and Fable now show all but Soft focus. Quick words come in quicker.
- **Mosaic, redrawn.** Every word is a tile, and the tiles always make one clean rectangle. A new one is let in where it belongs and the others slide and resize to make room; the one being sung lights up in the song’s colour. A line that ends on a long word gives it a large tile of its own along the foot.
- **Portal, redrawn.** The word being sung is always inside one window, a little larger, as under a lens. The window is in the album’s own colours and turns to the next of them at each word, and it changes from line to line: the line glides through it, runs up through it word under word, or stands still while the window goes along it.
- **Hinge, redrawn.** Phrases lie on the faces of a wheel, like the iPhone's time picker. It rolls on to each phrase as it's sung, letter behind letter, and settles; the last phrase folds back over the top and the next waits underneath. A verse is one long turn.
- **Both shows floating lyrics only over windows.** On a display set to Both, the floating lyrics and title card leave when no app window is open there, and come back with the first one.
- **Action words: easier to read.** Hide is out of sight for a moment, then looks out over the edge while it is sung; Free's letters come back as soon as they have flown; Dark and Sparkle dim the word less.
- **The lyrics show through behind the desktop player.** They are only a little out of focus while it is up, where they used to be blurred past reading.
- **Action words, all redone.** They now move with nothing but their own letters: no sparkles, flakes, halos or whirlwinds drawn beside them. Letters turn, float, fall and hop one by one, with weight and shadows; or the word itself burns like hot iron, freezes over in furry frost, soaks out red, snaps in three, melts, sinks or slips out of tune. They play fully in Book as well, in the page's own ink (Dark alone does not).
- **Book: each word moves as it is sung.** It comes up a little under the voice, stays up while it is held, and eases back.
- **Book: backing vocals burn in as they are sung**, a word at a time, with the same ember as the rest of the page.
- **Book: readings burn in as they are sung**, each with its own word. Nothing shows faintly beforehand any more, so **Faint next-word preview** is not offered for Book.
- **The desktop player is the album cover.** The artwork fills the card and melts into its own colours, with the song, the seek bar and the controls at its foot. The colours drift while the music plays and glow on the wallpaper, light follows the pointer, and the next two songs' covers stand behind the card. Search and the queue open in the same card, the cover drawn up into its corner, so nothing changes size or place. The record and the coloured box are gone.
- **A simpler menu-bar panel**, half the height. Lyrics, Wallpaper, Karaoke and Floating are round buttons, lit when on; the lyrics' source, a fresh search and tap to sync are one row; Settings, Guide, More and Quit are one line at the foot, with the player to follow, Discord and Check for Updates… under More.
- **Karaoke: learned tunes hear the singing more surely.** Learn tunes while I listen now reads the pitch of the vocal SCNet takes out of the song with SwiftF0, a small pitch model (MIT, 103 KB) that runs on this Mac, instead of the app's own pitch tracker and its gates. On synthetic singers over a band, through SCNet, it found the right pitch on 77 % of sung moments where the old way found 67 %, and 99 % of what it keeps is right where the old way had 83 %; it holds through vibrato and slides between notes, and keeps almost nothing between words. On six real songs it kept more than the old way on four, about as much on one and less on one (no right answer is known for those). A song played quietly is heard as well as a loud one. It still keeps only what is sung by the lyric lines, and only notes are kept. Songs learned before are learned again the new way, and each keeps its old tune until the new listens hold at least as much of it. Karaoke's live scoring and Apple's voice isolation, used where SCNet can't run, are unchanged.
- **Book: the camera moves on a slant** between lines, a few one way and then the other, and changes direction as it drifts through instrumental breaks.
- **Book: more like paper.** The page has long shallow bends that catch the light, the paper goes out of focus along with the type, and the highlighter is a real one's ink: it settles into the paper's grain, pools at its edges, streaks with the felt and is wet behind the pen.
- **Book: readings and translations are part of the page.** A reading is printed small over its word, and the highlighter takes in both. A translation has the line below its lyric, in grey: the prose there gives way to it. Sung lines are marked in six different ways, never the same twice running.
- **Book asks far less of the Mac.** The camera now moves a finished picture of the page instead of setting every letter again in every frame. On a MacBook Pro with two displays, its share of the graphics chip fell from about 80 % to about 25 %, and it takes about 40 % less processor time for the same frames. Between camera moves it draws 30 frames a second.
- **Translations read as sentences.** Lines used to be translated one at a time, so a sentence running over two or three of them came out in broken pieces. The Japanese lines of one sentence are now translated together, and the translation is shared out over them where a reader would breathe. With Apple Intelligence on (macOS 26 or later), the language model on your Mac reads a verse at a time, in any language it knows; Apple's Translation does the rest. Nothing is sent anywhere.
- **Lines already in your language are left alone.** An English line in a Japanese song no longer gets an English translation under it.
- **Book: words burn in and out.** The ink of a word catches in several places at once and the ragged holes spread and run together, with a thin ember at their edge, as it comes onto the page or goes from it, slowly enough to watch. A line comes in about a second before it is sung, so there is time to read it. As a song ends, or is skipped, all the page's words burn off and leave bare paper for the next song's introduction.
- **Book: the line being sung keeps to the middle of the screen.** The camera used to lean towards the next line, which could leave it well off to one side.
- **Book: one song gives way to the next on the same page.** An introduction at the end of a song comes at the very end, and its ink burns off as the next song's burns in. The change no longer drops frames: the next page is set out of sight, a little at a time.
- **Book: the title card has a real shadow**, sharp where the card is near the page and soft where it hangs off it.
- **Book: softer, truer blur** away from the line being sung, as a lens gives, with the same strength and in the same place as before.
- **Hide the menu bar shows the page's own top over Book**, its type and all, moving with the camera. It was a band of the album's colours. (Settings › App.)
- **Book: backing vocals don't move the camera.** It stays with the line being sung, and the backing words are set by it.

### Fixed

- With two displays, the lyric in the menu bar kept a processor core busy the whole time it was shown, and its copy on the other display showed two lines over each other as they changed.
- **The next line no longer shows over the one being sung.** In Scattered and Echo its first word waits faintly underneath, and the two lines roll up together as it is sung. Layouts that fill the stage preview it only once the line before has gone. In Japanese and Chinese, whole pieces of the next line stood there faintly up to four seconds early; only the next word waits now.
- **Romanisations and translations don’t cross.** Where one line runs straight into the next, the old one is gone before the new one comes.
- **Freeze: finer frost.** The frozen word is smooth, cloudy ice with a fine fur of frost at its edges. The white cracks through it are gone, and so are the thick needles.
- **Two versions of a song under one name.** An artist can list a Japanese song and its English version under the same title, on two albums and nearly the same length. The original could be given the English version’s lyrics; the album now decides, and lyrics saved before are looked up again.
- **The action word list opens at once.** Opening it built all 396 rows and their menus together, which held Settings up for over four seconds, and each change after it for half a second. Rows are now made as they come into view, and there is a search field over them. The symbol list is the same.
- **Mosaic, Hinge, Portal and Carousel: readings wait for their words.** A reading showed in its place before its word had come down, so the two lay over each other for a moment. They are also a little larger.
- **Action words no longer cover the words beside them** in Scattered and Echo. The line leaves room for what a word is about to do.
- **Song offset:** the note under it says which way to drag. **Lyric Card:** its window is blue, as Settings is.
- **Book: the strip over the menu bar covers macOS's own shade.** macOS 27 darkens the wallpaper to some three times the menu bar's height, and the foot of that showed as a dark line under a brighter band. Over a Book page the strip now reaches past it, unless desktop icons, a widget or the floating lyrics are up there.
- **Book: paper and type move as one.** In instrumental breaks the type slid a little over the paper as the camera went.
- **Action words no longer twitch as they finish.** In Book the word stood up to a pixel off its place in the line and hopped back once its action was over; in other layouts it hopped as its letters came to rest. It now begins and ends exactly where the line has it. On a display that is not Retina every sung word in Book had a smaller hop of the same kind; that is gone too.
- **Book: the right word acts in Japanese, Chinese and Thai.** A line without spaces was taken as one word, and its first character moved instead of the action word; a word timed in parts moved only its first part. The whole action word now moves, and nothing else.
- **Desktop player: a swipe brings the next song at once.** Its card, cover, title and all, comes forward under your fingers as the last one leaves, and the song before comes down from above. The place used to stand empty for a third of a second and more, until the player answered, and the card then faded in over a bare cover.
- **Skipping songs no longer stutters.** In Book, skipping a few songs quickly had the app set the same pages over again in every frame, and nearly every new song froze the picture for a moment. The next page is now set out of sight, each page is set once, and no music video is loaded underneath a page that hides it.
- **And in Hinge, Portal, Mosaic, Torque, Fable and Road.** There too, the first word of a line without spaces played the action instead of the action word.
- **Book: Japanese and other words timed in parts no longer twitch.** The letters of a word being sung were set apart from the line they stand in, and jumped by up to a fifteenth of a letter; a word timed character by character moves as one.
- **Lines shown twice.** Lyrics put together from Lyrimuse's two files could hold a line twice, a moment apart, and both copies lit up almost together. Lyrics saved that way now show each line once (the saved file is left as it is), and lines sung twice in a row are paired one with one when the files are read. Real repeats and echoes stay.
- **The welcome and the guide show Lunalyr with invented songs.** Their pictures and clips had real songs' words, and frames of a music video, in them. The welcome's picture of the menu-bar panel is no longer cut off at the sides.
- **Layouts: clean type.** A word no longer breaks in two (lef|t) in Scattered and Echo. Road's words keep clear of each other and of the screen's edges; Torque leaves room beside a big word; Mosaic's small words stack upwards instead of crossing; a Cutout label casts one shadow, not one per letter.
- **Lunalyr no longer gets heavier the longer it runs.** With Book or Text messages up, macOS's drawing system was left with more and more clean-up timers, until after a day they kept two processor cores busy and took hundreds of megabytes. Each of those layouts is now drawn as one layer, which leaves none behind.
- **Karaoke's full screen can always be left, with one display too.** It covered the only screen, menu bar and Dock included, put Karaoke Controls away, and Esc did nothing until the screen had been clicked, which nothing said. Now moving the pointer on the full-screen display fades in a small bar at its top centre, as over full-screen video, with **Exit Full Screen**, **Karaoke Controls…** (leaves full screen and opens the window) and **End Karaoke**; it answers the first click and fades out 3 s after the pointer rests. With every display covered, Lunalyr takes the keyboard as full screen starts, so **Esc** (or **⌘.**) works at once, and gives it back to your app afterwards.
- **Japanese romaji reads words as they are sung**: 明日 *ashita*, 身体 *karada*, 笑い声 *waraigoe*, 真っ新 *massara*, a lone 顔 *kao*, and many more the system reads formally or takes apart. A reading a lyric gives in brackets, 今（いま）, is used and no longer read twice; endings in katakana and simplified kanji are understood.
- **The menu-bar panel lists a song's other lyrics by itself.** It said there were none until you searched; now it looks once when you open it.

### Removed

- **Lyrimuse local files.** Lunalyr no longer reads lyrics from a folder of Lyrimuse exports, and the setting is gone. Where a song’s two files there held two languages, the lines took turns between them. Files in the folder are left alone, and importing an LRC or TTML file for a song works as before.
- **Five visualisers and fifteen GPU effects.** Silk Ribbons, Wavefield Original, Wavecore, Light 3D and Colour Strata; and Plasma, Kaleidoscope, Aurora, Fractal, Marble, Silk, Mirror, Rings, Vortex, Orbit, Strata, Curtains, Ribbons, Prism and Tidal. If one was chosen, its nearest takes its place.
- Karaoke's five scenes drawn in code (City at Night, Rain on Glass, Sunset Sea, Aurora and Highway) and **Background › Scene Only**. A song with no music video and no drama clips now shows your own wallpaper behind the lyrics; on the full-screen display, or where Your wallpaper would show through, your desktop picture is drawn there (over the cover's colours when it can't be read), never black. A saved Scene background becomes Music Video, Else Dramas.

## [2.4.0] - 2026-12-09

### Added

- New layout **Road**: the lyrics drive into the screen. Each word rushes up from below the stage trailing two to four headlight streaks and lands big at the front, and the words before it slide back towards the horizon a little above the middle, so the last few stay in view. Every word lands at a place of its own across the road, a held word creeps forward while it's held, and a duet's second singer keeps to their own side in soft peach. Find it under Bold in the layout menu; it joins the Custom Mix rotation only if you add it.
- New layout **Book**: a close-up of a book page, an endless wall of prose written for Lunalyr with each sung line set into it. The camera swings from line to line with a hand-held drift and a lens's depth of field, so only the sung line is sharp. Each word inks in from its own direction and is highlighted in time with it, by highlighters in pastels of the wallpaper's own colours. Lines that come quickly after each other are set close together and seen together; in an instrumental break the camera drifts on over the prose. Japanese, Chinese, Korean, Spanish, French, German and Portuguese songs get prose and type in their own language, and translations are pencilled above their line. A small stage shows the verse as a paragraph, and Reduce Motion holds the camera still. Find it under Calm in the layout menu; it joins the Custom Mix rotation only if you add it.
- **Lunalyr Guide**: an optional in-app guide, 23 searchable pages covering every feature, pictured with the app itself. Open it with **Lunalyr Guide** (⌘?) in the menu-bar panel, **Help › Lunalyr Guide**, **Settings › General › More options**, or the link on the welcome's last step. It never opens by itself.
- **Karaoke: backing vocals on their own lane.** In Stage, Neon and Band, the backing words a line carries in brackets leave it for a lane above, a little smaller, with their own 3, 2, 1 countdown into their first word.

- **Text messages, picture cards**: a line that plainly names one of 14 things arrives as a card with a moving picture over its words: a place, rain, a time, a weekday, a call (with the song's cover and artist), the sea, a drive, a flight, a heartbeat, money, the moon, snow, fire or a birthday, in English, Japanese, Korean and a few words of other languages. Cards are rare on purpose: never for a line already sung, and several lines apart. Views from above are real ones from Apple Maps; if one can't be loaded in time, the line is an ordinary bubble. Turn them off in **Settings › Look › Animation › Picture cards** (with Text messages or Custom Mix chosen).
- **Karaoke: the notes ahead.** For a song whose tune Lunalyr knows, the pitch strip shows the notes coming, as pale bars you sing along, and Pitch is judged by them. It learns a song's tune when you sing it with the song's own vocal audible, and knows it the next time, even with the vocal turned down. Only notes are saved, never sound, on this Mac.
- **Karaoke: learn tunes while you listen.** Karaoke Controls › Song Melodies › **Learn tunes while I listen** (on by default, also in the welcome’s Karaoke step) learns the songs you play in Music, Spotify and other music apps, with Karaoke off too, so their notes are there before you first sing them. It hears only the music app, never the rest of the Mac's sound, and needs timed lyrics. A song heard more than once keeps what its listens agree on, up to four. One play is one listen, with any pauses, skips and rewinds in it; after four it listens again only to parts fewer than two of them heard. It pauses in Low Power Mode, and songs from a browser or AirPlay aren't learned this way.
- **Karaoke: learned tunes know far more of the song.** Learn tunes while I listen now takes the vocal out of the song with SCNet, a music separation model that runs on this Mac, instead of Apple's voice isolation, which is made for speech. On test songs whose tune was known, it got 68 to 76 % of the sung notes right, where Apple's got 8 to 45 %. It works on 11 seconds of sound at a time and keeps only the notes. Songs learned before are learned again. Apple silicon only; Intel Macs keep the old way. It adds about 45 MB to the app.
- **Karaoke: UltraStar charts.** Karaoke Controls › **Song Melodies** adds UltraStar .txt charts, matched by title and artist or added for the song playing. Each is lined up with the lyrics' timing, and left out if it doesn't fit the version you're playing.
- **Text messages** chat screen in full screen: the chat screen now covers the menu bar and the Dock and fills the whole display, like a full-screen app (app windows on that display stay behind it). The full-screen button at the right of the chat's header, or Esc after clicking the chat, leaves full screen. A display you leave stays out of full screen, even after relaunching, until you press its button again. With Your wallpaper as the background, the chat behind the bubbles is black in full screen, because the desktop picture can't show through.
- **Hide the menu bar when no windows are open** (Settings › General › On screen › More options, off by default): on each display with no app windows over the desktop, the wallpaper runs to the top edge and covers the menu bar. Move the pointer there and it makes way; it comes back shortly after the pointer leaves and any menu closes. Over music videos, Wavefield Original, Wavecore, Light 3D and Karaoke's backgrounds the top is black instead, fading into the picture. Your wallpaper keeps the menu bar. The microphone, camera and screen recording dots are hidden with it.

### Changed

- **Cheer pad**: the four tiles play real crowd recordings (applause, a cheer, laughter and an "aah"), instead of synthesised sounds.
- **Karaoke score card**: it now comes in when Karaoke pauses the song at its end, not as the last line leaves. If the pause lands on the next song, the card stays over it until that song has played a moment.
- **Karaoke keeps its lyrics on**: while Karaoke is on, Hide lyrics can't hide the karaoke screen's lyrics (a note says so, and the switch is greyed); your choice holds again once Karaoke is off. A mirrored display no longer hides karaoke lyrics, and the karaoke screen draws them whatever its display is set to.
- **Karaoke title card**: no dark shade in the corner behind it.

- **Instrumental breaks** are now three large typing dots, as in Text messages, that light in turn and move with the music. They replace the glowing orb for everyone. The orbs and their **Orb style** picker are gone; **Settings › Look › Animation** still turns the dots on or off.
- **Text messages**: the singer now changes sides at every verse or chorus, in every song, not only songs without backing vocals. A duet's second singer and credits always reply from the other side, and switch with the singer. Backing vocals are now full-size bubbles, always across from the line they belong to, whoever sings it; a line made only of backing vocals answers the line before it. Bubbles on the right are violet and bubbles on the left are grey.
- **Text messages**: reactions no longer repeat. Within a verse or chorus, a line repeated from the last four bubbles gets no reaction, and an emoji doesn't show again within four bubbles. If a bubble's first emoji was just used, it takes another of its words' emoji. A chorus that comes back after a verse gets its reaction again.
- **Text messages, the top of the thread**: bubbles now blur little by little as they go up, over the last three or four, instead of only the topmost one blurring whole. In the chat screen and on the wallpaper. With Reduce Motion on they only fade.
- **Text messages, bubbles in and out**: a new bubble opens from a small, tilted sliver and glides to a stop while the thread rises, instead of popping in with a bounce. At a new verse or chorus the old bubbles whip up and away together once they're sung, and the new section's first bubble flies in from below. Near the top a bubble goes back whole, softer and fainter, instead of being cut across by a fade. The chat screen keeps its history: it gets the new entrances, and its oldest bubbles go back softly under the header. Karaoke gets the new entrance. Reduce Motion fades.
- **Text messages, translations**: a line's translation now replies in a bubble of its own from the other side, much smaller than the line, a moment after it begins, with the line it answers small and faint over it, as Instagram shows a reply. It used to sit small under the words. A translation that only repeats the line is left out.

### Removed

- **Action words**: Sunlight (the warm sheen and rays on *sun*, *sunrise*, *light up* and the like) is gone. Those words stay still; Moonlight is unchanged.

### Fixed

- **Memory while learning tunes**: Learn tunes held about 900 MB of graphics memory for the whole of a listen. It now loads its model for each piece of the song and lets it go after, keeping well under 250 MB.
- **Hear mics**: it plays through this Mac's output instead of back into the mic, so most USB and wireless mics, which failed to open before, now work.
- **Karaoke scoring scored nothing** on some mics: a notice macOS sends as a mic settles closed it right after it opened. The mic now stays open.
- **Japanese karaoke type**: dense kanji no longer clog into blobs at karaoke sizes.
- **Music videos after a YouTube block**: when YouTube asked to confirm you're not a bot, every video it refused was remembered as "can't be embedded", so videos stayed off long after the block lifted. Three refusals within ten minutes are now taken as a block: nothing is remembered and YouTube is left alone for half an hour, with a note in Settings.

- **No lyrics on the wallpaper for some songs**: a song Lyrics+ / KPoe had timed only by line showed its lyrics in the menu, but the wallpaper showed an instrumental break all the way through. Its lines now show, with estimated word timing as other line-synced songs have.
- **Credits on Japanese songs**: a song with many kanji was taken for a Chinese one, and showed credits such as "词： …" in Chinese. Any song sung with kana now shows them in English ("Lyrics by: …"), as other songs do.
- **Karaoke scoring after a skip back**: skipping back once the last line had gone left the microphones closed for the rest of the song. They open again now, and the new score takes the first one's place. A part you sing again replaces your first try at it, whenever you skip back.
- **Karaoke pitch strip, choppy**: your line no longer grows in jerks or breaks up inside a held note. It is drawn a moment behind the beat line, so its next point has always arrived, short dropouts are joined, and a note you are holding is followed through breath and consonants.
- **Karaoke pitch strip**: steadier notes, for your own voice and for the song's (the faint grey line). The tracker now follows one voice from moment to moment, so a brief slip to another octave, a harmony or the band moves the note less often; scoring reads the same notes. The strip also leaves out blips under 0.06 s, no longer draws lines up and down between separate notes, moves a held note's bar to another lane less often, no longer redraws notes you have finished, leaves your dot where it was while you breathe, and glides when it follows your voice instead of moving in steps.
- **Karaoke sweep with Scoring on**: the glow from your voice now follows the sweep instead of lighting the whole word at once, comes in and fades softly, and the letters no longer grow, bend or snap back. Where a source times two words over each other, the sweep runs on smoothly instead of leaping.
- **Readings under the lyrics** (romaji, pinyin and so on): with Show next word on, the next word's reading now waits faintly under it and comes up with it. Before, only the lyric was shown ahead and its reading cut in as the word was sung. In **Text messages**, **Spoken** and **Cutout**, Japanese, Chinese and Thai words set as one run now get the preview too, with their reading; most had none.
- **Text messages, readings**: romaji and other readings are now swept with their lyric, and what is still to be sung waits faint as the lyric does (in Karaoke too); they used to be fully lit from the line's first character. They are also no longer set with double spaces.
- **Action words**: Stretch no longer pulls a whole Japanese, Chinese or Thai line wide, past its bubble; a long run opens about as far as a three-character word.
- **Text messages**: with Show next word on, a word that hasn't been sung yet now waits faintly where its entrance starts (a little lower and smaller), then glides up into place. Before, it sat in its final spot and a second copy rose from below. This affected the wallpaper and the preview in Settings.

## [2.3.0] - 2026-11-30

### Added

- After updating to a version whose onboarding is new, Lunalyr shows onboarding once at the first launch (as **Show Welcome Again…** does: finishing just closes it). Closing it counts; quitting with it open shows it again next launch. That launch skips the "See what's new in the menu bar" note; the What's new card still waits in the menu-bar panel. Fresh installs have the first run as before.

- Onboarding asks for every permission: a new **Sound** step after Your music lists **System audio** (for the visualisers and Karaoke's Pitch score) and the **Microphone** (Karaoke scoring and Hear mics), each with what it's for, whether it's allowed, and Allow Access… or Open Privacy Settings. Continue asks macOS about whichever it hasn't asked about yet, the microphone first, then system audio, and the step says so first. System audio shows Allowed once Lunalyr has heard sound through it; until then "Asked", since a refusal and silence look alike. Once macOS has asked, Karaoke's Pitch score hears the song without first turning on a visualiser wallpaper.

- **Chat screen**: with the Text messages layout on the wallpaper, the whole wallpaper becomes a chat screen. Up next runs down the left as conversations with their square album covers (click one to skip to it), with the songs that played as a row of covers above, and a search box to find songs and play one now or put it next in Up next (Apple Music). The song playing sits at the top with its cover (animated when Apple Music has one), a seek bar under its name and the controls. Your wallpaper fills the chat (the music video, with Music video), with the lyrics over it placed as a chat app places messages, at about twice their size, and the song's cover as the singer's picture. The sidebar hides, folds to covers on a narrow display, and takes clicks and typing the way the desktop player does.
- New layout **Text messages**: the lyrics as a chat thread. Each line is a grey bubble on the left, like a message you've received: it arrives its whole size and its words glide up into place out of a soft blur as they're sung, still easing in until each ends, and sweep from faint to white with a soft glow (or make the word entrance you pick), and earlier bubbles scroll up and fade. The text is set in the system font, as chat apps set it. Bracketed backing vocals and the song's credits reply from the right in smaller violet bubbles, like sent ones; a song with no backing vocals goes back and forth instead, each verse or chorus on the other side. A gap in the singing shows a typing bubble with three dots (with Interludes on). Word symbols become one colour-emoji reaction per bubble: as the word is sung, the emoji pops up big above the bubble with a wobble, then drops into its pill-shaped badge on the corner. The text is white, as chat apps set it; with Custom gradient the replies' bubbles take your own colour. Sung sweep, action words, Cutout · Highlight, romanisation Below and translations work inside the bubbles. Find it under Playful in the layout menu; it joins the Custom Mix rotation only if you add it. Karaoke mode has it as a layout too: each line's whole bubble arrives ahead of its singing so you can read on, sweeps as it's sung, backing vocals reply, the typing bubble fills breaks and 3, 2, 1 counts into each verse.
- **Cheer Pad** in Karaoke Controls, below the microphones:
  - **Four sound tiles:** Applause, Cheer, Laugh and Wow. They play through this Mac, mixed with the song, at the **Sound volume**, which stays Off until you set it. The sounds are made by Lunalyr itself, not recorded, the first time one plays.
  - **Float on the TV:** four silent emoji buttons (👏 🔥 ❤️ 😂). Each tap floats its emoji up the right edge of the karaoke screen for 3 seconds, clear of both lyric rows. Up to 24 can be in the air at once. With Reduce Motion they fade in and out in place.
  - **Cheer when a score is 90 or more** (off by default): as the end card shows a score of 90 or more, Applause plays and 👏 🔥 float up, once per song.
- Karaoke lyrics, round three:
  - **Readings ›** in the karaoke panel: Off, Romanisation, Translation or Both (until you pick, it follows Settings › Lyrics). The romanisation sits under its line and is wiped with it; the translation (the lyrics' own, else one made on this Mac) sits under that, smaller, and is never wiped. Stage and Neon show both; Band and Scroll show the romanisation only. Karaoke romanises by itself when Settings' readings are off, in Settings' language; "In place of the line" still replaces the line.
  - **Rows that never collide:** Stage and Neon space their two rows by the deepest stack (romanisation, translation, backing line) under any line of the song, worked out once per song; Band moves its line up when a backing line would touch the next one. The romanisation no longer repeats the backing words.
  - **Duet parts:** lyrics that say who sings each line (Apple's lyrics, also through Lyrics+) wipe the other singer's lines, and lines both sing, in coral; the main singer's keep the layout's colour. For lyrics without parts, Alternate Lines colours the bottom row's lines; the duet colour can be changed (Karaoke Controls will offer both) and is drawn exactly as picked.
  - **Voice-lit lyrics:** while Scoring listens to a picked microphone, the word being sung glows with your voice (louder is brighter and a little bigger, vibrato shimmers, and the word bends up to 6 px with your pitch). The glow only adds light; the letters' colours never change. With Reduce Motion, the glow only.
  - **A new karaoke font, no outline:** SF Pro Rounded Heavy, with Hiragino Maru Gothic for Japanese (Apple SD Gothic Neo for Korean and PingFang for Chinese songs), lifted by a soft drop shadow instead of an outline. White letters can be hard to read over a very bright picture.
- Follow AirPlay and other apps: songs AirPlayed to the Mac from an iPhone or iPad, and other apps that show what they play in Control Center, now get their lyrics in sync, read from macOS's Now Playing. A song playing this way wins over a paused Music, and the menu-bar panel names it ("YOASOBI · AirPlay") with its playback buttons off. On by default under Automatic (Settings › General › Music players), or on its own with the new Player choice **AirPlay**; podcasts, TV and anything without an artist are left out. A karaoke video playing in a browser is read as the song it names.
- Karaoke mode sets Player to AirPlay while it is on, and puts the player you had back when it goes off (unless you picked another meanwhile). Turning it on shows a short how-to: your Mac can't lower vocals itself, so turn on Sing in Apple Music on an iPhone or iPad and AirPlay it to the Mac, or play a karaoke video. **How to Sing Along…** in the menu-bar panel and in Settings shows it again.
- Karaoke mode, round two: with Karaoke on, the menu-bar panel turns into karaoke settings (Layout, Font, Title, Background, Full screen, Scoring and How to Sing Along…), with Lyric timing, the music video's rows, Pause, Hide lyrics, Floating and Player below; the usual rows come back when it goes off.
  - **Layouts:** Stage, plus **Neon** (two centred lines of white outlined letters that light up pink as they're sung), **Band** (the line being sung on a dark band at the foot, the next one smaller under it) and **Scroll** (the line being sung large on the left, rolling up).
  - **A karaoke font:** SF Pro Rounded Heavy with Hiragino Maru Gothic for Japanese, with no outline and a soft shadow (round three, below), or your lyric font.
  - **Backing vocals** get a line of their own: the bracketed words are lifted out of the lead line and set smaller under the word they echo, wiped on their own timing in aqua.
  - **The title** moves out of the lines' way: a card in the middle through the intro (gone before the first line), then small in a top corner for the rest of the song. A song that starts singing at once shows the corner only.
  - **Backgrounds:** the song's music video, otherwise a scene drawn in code (City at Night, Rain on Glass, Sunset Sea, Aurora or Highway); or videos from a folder of your own, muted, one after another; or your wallpaper as it is. Your wallpaper settings are untouched and come back when Karaoke goes off.
  - **Full screen:** the karaoke screen covers a display (a TV, say), menu bar and Dock included, while you use the Mac's own screen as usual; no system setting changes. It covers the display Karaoke was turned on from, and only that one: the other displays keep their menu bar and Dock. Click it and press Esc, or choose Full screen › Off (until Karaoke is next turned on).
  - **Scoring** (off until you turn it on): listens to a microphone and scores how you sang against the lyrics' timing, out of 100 (presence, timing, steadiness, expression and, from the song itself, pitch: see below), shown as a live strip and an end-of-song card (see below). The first time, macOS asks for the microphone; nothing is recorded or leaves the Mac.
- Karaoke's **drama backdrop**: a song with no music video now plays, behind the lyrics, a muted random part of a long official K-drama compilation, as coin-karaoke rooms do. Six fixed videos from SBS, KBS, CJ ENM and MBC (one is a K-pop stage compilation) stream from YouTube in its embedded player; nothing is searched for. Each song starts a different video at a random place (never the first or last three minutes), and every 20–30 seconds it cuts hard to another random part, of the same video or another. It keeps its own time, not the song's, freezes on its frame while the music is paused (including Karaoke's stop at each song's end), and plays on one display only. The picture is enlarged from the top so the burned-in captions along its bottom 16 % fall off the screen, at any screen shape. A video YouTube won't embed is skipped for the session, one that won't load is rested, retries slow down each time, and with none left the scene shows.
  - **Background › Music Video, Else Dramas** (the default) shows the song's own music video, else the dramas, else the scene. The new **Dramas** choice always uses the compilations. Scene Only, My Videos and My Wallpaper are unchanged.
- Karaoke scoring with several microphones (engine and settings; its on-screen look is above):
  - **Pick each microphone beforehand.** Scoring doesn't listen until at least one is picked, and System Input is gone: the panel says "Pick at least one microphone to start scoring". A pick is a whole device or one input of an interface ("Scarlett 4i4 · Input 2"); each carries a name ("Mic 1" until it is named; naming comes with the new look) and its own colour. A microphone chosen before becomes the first pick.
  - **Each mic is scored on its own**, and the song gets one score: the mean of the mics that sang (at least 20 % of the words' time). A mic that is unplugged or fails is left out while the others carry on.
  - **Top scores of the last 30 days**, saved on this Mac: each song's score, title and artist, who sang, and the date.
- Karaoke scoring hears the song too: a new **Pitch** part (30 of the 100) judges each held note against the song's own vocal, isolated from the Mac's audio with Apple's built-in voice isolation, where it is heard clearly, and otherwise against the song's chord and key (**Key fit**: chord tones count fully, other notes of the key 70 %, the rest 20 %, less for notes out of tune). It uses the visualisers' system-audio capture, shared with them, and only once that capture has worked on this Mac: Scoring never asks for it. Without it, Pitch is left out and the other parts make up the 100. New weights: presence 20, timing 20, steadiness 15, expression 15, pitch 30. Each song's result is logged on the Mac (Console, category "karaoke") so the first real nights show how well the tune was heard.
  - **Every voice on one note grid**, 2.5 octaves tall, that follows the singers up and down (the live strip above).
  - Fixed: an octave leap sung without a break was read an octave low for the whole note; it is now followed once it lasts 30 ms.
  - Fixed: a song whose last line runs into its final second never showed its score, now that Karaoke pauses each song just before it ends. The card now also comes when the song reaches its end, once each time it is played.
- Karaoke scoring's new look on screen:
  - **The live strip:** every mic's pitch on one shared note grid, 2.5 octaves tall, leaning at the left of the picture and following the voices. Each mic is just its colour: its held notes as bars on their lanes, a thin line for the rest, a dot at "now" and the note it is on ("G3"); no names while singing. A voice outside the grid shows as an arrow on the edge it left by, with its note. When the song's own melody is known, it runs under the singers as a faint white line. The song's title moves to the top right while the strip shows. The old ribbon is gone.
  - **The end card:** the song's one score, large, with who sang (each over a rule in their mic's colour), the song, and "Top scores · last thirty days": the top five, tonight's marked *tonight*, older ones with their date, this song's score lit in the accent, and "New No. 3 of the last thirty days". A small line says whether Pitch used the song's melody. No panel: the picture is dimmed with a vignette behind the type, never the lyrics.
  - **Night stats** between songs, once more than one song has been sung tonight: each singer's best of the last 30 days (with "New · up from 95" when tonight beat it), their average and number of songs, and tonight's range on one shared scale, from the notes they held. **Up next** shows the next song when Apple Music's queue says what it is. Ranges are kept in memory for the night only.
  - **Everything animates:** the strip slides in before the first line and out after the last, a voice entering pops in, arrows fade in and out; the card's score counts up, its rows come in one after another and this song's row lights last; the stats count up and their ranges grow. With Reduce Motion each piece is a short fade instead.
- **Karaoke Controls**, a window for the karaoke night (Karaoke Controls… in the karaoke panel, and the Window menu): Now Playing with Pause and Next, the Scoring switch, the microphones, the karaoke settings (Layout, Font, Title, Background, Full screen), and the top scores of the last 30 days, tonight's marked "Tonight", with Clear Ranking… (it asks first). It never sits on the full-screen karaoke display: it moves to another display, or waits out full screen when there is no other.
  - **Each microphone** has its colour, a name you type (shown on the screen and in the ranking), what it is ("Mic 2 · Scarlett 4i4 · Input 2"), a live level, and a remove button. **Add Microphone ›** lists every input device and each input of an audio interface.
  - **Hear mics through this Mac** (off by default) plays the picked mics through the Mac's output, each with its own Volume, Echo and Reverb (all Off until you raise them) and an Effects preset (None, Hall, Room or Stadium, which sets Echo and Reverb). It works with Scoring off too, and scoring always hears the mic without the effects. Use headphones, or speakers away from the mics; Bluetooth adds a delay.
- The menu-bar panel's **Microphones ›** menu as designed: plain microphones first, then each audio interface under its own heading ("Scarlett 4i4 (4 inputs)") with its inputs; picks are checked with their Mic number, and a picked microphone that is unplugged stays listed, greyed. The privacy line now reads "Listens only while Scoring or Hear mics is on. Nothing is recorded or leaves this Mac.", and macOS's microphone prompt says the same.
- Karaoke mode stops after each song, as karaoke rooms do: the music is paused just before a song ends, so the next one doesn't start by itself. Press play to go on. Over AirPlay the pause reaches the iPhone or iPad playing.
- Karaoke mode: a **Karaoke** switch in the menu-bar panel (and in Settings › General › On screen) sets the lyrics the way karaoke rooms do, in place of the layout, on the wallpaper and in floating lyrics. Two lines sit in the lower third, the top one from the left and the bottom one to the right. White letters turn karaoke blue as each word is sung. The next line is always waiting, and a numbered badge counts 3, 2, 1 into each verse after a break. Romanisation, when shown, sits under its line and is wiped with it. It works over any wallpaper, a music video included. The layout comes back when it is turned off.
- Action words: a new candidate action, Hide (a hole opens under the word, which drops into it and pops back up). Like any candidate it moves only words you add to your own list (hide, hidden, burrow, underground are suggested) until it is approved for the default list.
- Action words: phrases of two or three words. "fall apart" shatters on "apart" where "fall" alone would dip, "let go" floats and "turn around" spins; a phrase moves its last word. A few phrases keep their words still ("take a break", "out cold", "ice cream"). Phrases can be added to the action word list too.
- Action words: more words for the existing actions: swirl and orbit (Spin), balloon, feather and hover (Float), collapse and crumble (Dip), expand and towering (Grow), blur, haze and mist (Dissolve), fracture and splinter (Shatter), hollow and canyon (Echo).
- Action words: seven new actions, in the default list and in the other languages' built-in lists: Sunlight (a warm sheen sweeps across the word and soft rays fan up behind it) for sun, sunshine, sunset, dawn; Moonlight (the same sweep in cool silver) for moon, moonlight, starlight; Rush for rush, chase, escape, racing; Glitch for glitch, static, signal, error; Sparkle for shine, diamond, gold, stars; Free (the end of the word flies off and comes back) for free, freedom, break free, fly away; Stretch (the word is pulled long and snaps back) for stretch, reach, distance, far away.
- Action words: "let it go" now floats and "glass" shatters ("a glass of" and "raise a glass" stay still).
- Lyric cards show the line's translation under it, as the wallpaper does (from the lyric source, or translated on this Mac), when Show translations is on, and a whole-line reading where the wallpaper shows one: on the still card and in animated GIFs and videos.
- Desktop player without hovering: **Search and Queue…** in the menu bar opens the player on the display with the pointer, its search ready to type in, and keeps it up with the keyboard until Esc, a song is picked or another window is used. A shortcut does the same (⌃⌥⌘S, or ⌃⇧⌘S), off until switched on in Settings › General › Shortcuts.
- Looks: share a Look. Right-click a Look in Settings to export it as a small file or copy it as a code; import a file, paste a code, or drop either on the Looks. A Look carries its wallpaper type, layout, typeface, entrance and highlight colour, nothing else. An imported Look is added to your Looks and changes nothing until you choose it. A file from a newer or older Lunalyr still comes in, with anything this version doesn't know set to a safe choice.
- What's new: after an update, a small card at the top of the menu-bar panel names a few of the release's new things, and stays there until you close it. About Lunalyr keeps the list under the version. A new install doesn't show it.
- Menu bar: a lyric sheet. The button at the end of the song's progress row lists every line of the song, the one being sung marked; click a line to play from there. It's also a way to read the lyrics with VoiceOver. It never shows while the lyrics are hidden.
- Menu bar: "Wrong lyrics?" beside where the lyrics came from (in the lyric sheet, and on the line's right-click menu) lists the other lyrics found for the song; pick one to use it for this recording, as Settings › Timing & sources › Find lyrics does.

### Changed

- **Onboarding, rebuilt** ("Stage"): seven steps, always dark, each opening on a real recording or still of Lunalyr edge to edge, with its words on near black below it (never over a lyric), titles in SF Pro Expanded, one peach accent, thin progress segments along the top, and Back and Continue at the foot. The recordings are silent, play only while their step is showing (a still frame under Reduce Motion), and all onboarding media together stay under 6 MB.
  1. **Welcome**: a montage of the app at work (the chat screen, Fable, karaoke, Hinge); "Every word, right on time."
  2. **Your music** (no picture, to give the access list room): Music's and Spotify's access with Allow Access… or Open Privacy Settings, the Follow choice, other players (turned on in Settings › General) and songs AirPlayed from an iPhone or iPad (followed with Player on Automatic). macOS asks about the players on Continue, as before.
  3. **Sound & microphone** (over Karaoke's pitch strip): unchanged; showing it asks nothing, Continue asks about the microphone, then system audio.
  4. **Look**: the live wallpaper preview, then Wallpaper, Layout (Custom Mix and four layouts as recorded stills, the one in use always among them), Typeface (the sample line set in each face) and Video (Play music videos as the wallpaper, Framing, and Search YouTube, still off by default with what it sends). Music videos is no longer a step of its own, and the typeface is chosen here.
  5. **Lyrics** (over a recording of a Japanese line with its reading and translation): where lyrics come from, timing nudges, readings, Show translations and Translate lyrics on this Mac (macOS 15 and later).
  6. **Karaoke** (a recording of the Stage or Neon look, picked above the words; picking only swaps the recording): what it is and where it lives. Nothing here turns Karaoke on.
  7. **Encore**: the desktop player, floating lyrics (the same switch as the menu bar's Floating), global shortcuts (off by default), Discord status as Off or what it shows (with the recording of it), lyric cards, and a still of today's menu-bar panel with the line in the menu bar and Launch at login. Then Done, or on the first run Open Settings. The separate Done step is gone.

- Sung sweep, the default lyric colour, works like Apple Music's lyrics: words are grey until the sweep reaches them, fill with two close, soft pastel colours from the cover as they're sung (a very faint blue when the cover is mostly black and white), and each word rises a little as it's sung (not with Reduce Motion). Every layout sweeps across the word, Torque, Fable, Hinge and Mosaic included, and a word on its highlight card (Cutout, Portal, Mosaic) fills in from faint to full ink on the card. Lyrics without timing are white.
- Menu bar: the Look pictures are gone from the panel (Looks stay in Settings). In their place, a Lyrics section while a song plays: Source shows where the lyrics came from ("LRCLIB · Word by word") and opens a list of the other lyrics found to pick from, saved for this recording; and Search every source again.
- Layout picker: Scattered is "Words of every size along the line."
- Scattered reads as a line: every word sits on one level baseline, upright, and a line takes one or two centred rows. Its held words are still bigger, some in capitals.
- Action words fit the time a word has: a quickly sung word plays its action faster, so it's over soon after the word instead of carrying on for up to two seconds. A word held about a second or longer moves exactly as before. Spin, Burn and Shatter speed up less, so nothing flickers, and Shake, Heartbeat and Glitch keep their pace.
- Action words: Heartbeat no longer sends rings out around the word. The word still thumps twice on each beat, glowing and warming a little, and its symbol still beats in.
- Lyrics no longer turn dark by themselves on light wallpapers: automatic colours (Static white, Album drift, Sung sweep) stay light everywhere. Only colours you pick are ever dark.
- Colours you pick are drawn exactly as you picked them: a Custom gradient with Pastel off (no lightening, darkening or Colour strength) and a custom highlight colour, Cutout's and Portal's tiles included.
- With the text backing off, a light shade comes in only where the lyrics would be really hard to read (white on a near-white wallpaper), just enough to read them.
- Hinge: readings (romaji and the like) are set smaller and lighter under the words, as Fable sets them.
- The action word list marks Hide as a candidate.
- Desktop player with Music: picking a song in the search now adds it to the start of Up Next, as Music's Play Next does, and skips to it, so the rest of your Up Next stays queued. Library and Apple Music songs both work; albums still open as before. If Music won't take it, the song plays as it used to.
- Settings: fine-tuning moved under More options. Motion speed (Wallpaper), Video dimming (Music video; Darkening, shown for every wallpaper, darkens the video too), Sensitivity (Music response), Title strength (Text) and Echo's Repeats (Animation, now under Word entrances, no longer a section of its own). Nothing changes what they do or how they're set.
- Settings › Text › Shown with the lyrics: "Show the song title at the start" and "Keep the song title on screen" are one choice, Song title: Off, At the start or Whole song.
- Cutout: a word's label now turns over onto it like a flap, a little past flat and back, and carries on over as the next word's label turns on. It used to press in from the word's leading edge. The turn is measured on each label, so a label with a reading under its word, or a script that reaches high and low, turns as a taller card, and the word and its reading change colour only where the label covers them. With Reduce Motion the label still simply fades in.
- Torque with "Cutout · Highlight": a highlighted word's thick edge is now its card's, a darker shade of the card that grows in after the word lands, so the letters' own dark edge no longer shows below the card. A card also leaves room above it, so it no longer covers the reading of the row above.
- Action words: Freeze no longer draws rows of thin spikes along the top and foot of the word; the frost sheet, crystals and glint stay. Dark's shadow is a soft rectangle round the word instead of an oval, and its ink sweeps on as a smooth rectangle with a straight soft front instead of a wavering blob.
- Lyrics: translations are one size in every layout (Spoken and Cutout drew them a little smaller).
- Settings › Romanisation & translation: readings' Display choices are named as translations' places are (Off, Under the line, In place of the line, were Below lyrics and Replace lyrics), and "Import Reading LRC…" is "Import Readings from LRC…".
- Lyrics: translations lean like italics (in Latin, Cyrillic and Greek; Chinese, Japanese and Korean stay upright), so with a whole-line reading on as well, the reading and the translation no longer look like two translations. On cards too.
- Desktop player: the queue lists Music's real Up Next after the playing song, in the order it will play (shuffle and Play Next / Play Later included), instead of the playlist's order. Clicking a song there skips forward to it, so the songs after it stay queued. It is read while the queue is open, even with Look ahead in the queue off; when it can't be read (another player, Low Power Mode), the queue shows the playlist as before.
- Cascade is merged into Spoken: the two drew the same rolling column of words. Anything set to Cascade (your layout, Looks, remembered styles, lyric cards, Custom Mix's rotation) now uses Spoken, with the same word entrance. Night drive uses Spoken, and the welcome shows Torque in Cascade's place.
- Constellation is merged into Scattered: with its links off it was a sparser Scattered. Anything set to Constellation now uses Scattered, with the same word entrance. Its Spread and Links sliders are gone. Star chart uses Scattered.
- Custom Mix's rotation gives Spoken and Scattered the songs Cascade and Constellation had.
- Cutout's words are about a quarter larger, so it no longer reads small on a laptop display. Spoken is unchanged.
- Mosaic: only words sung for half a second or more are set letter by letter.
- Visualisers flash at most three times a second for everyone; Reduce Motion and Dim Flashing Lights still calm them further.
- Beat punch now starts at the middle of its range. If you never moved the slider, the visualiser's beat flashes are half as strong; drag it right for the old strength.
- Echo's Repeats now start at 120% instead of the slider's top, 180%. If you never moved the slider, Echo's repeats are a little quieter.
- In Hinge, Portal and Mosaic, the Entrance menu lists only the entrances those layouts show on sung words. An entrance you already chose there stays listed. The built-in Poster Look (Hinge) now uses Match the style.
- Text › Typeface: "Font variety" (Off, Editorial, Random) replaces Randomise lyric fonts, Add Editorial typography and Editorial amount.
- Text › Displays shows only when more than one display is connected.
- Settings uses one accent colour (blue) throughout.
- Discord's status is one choice: Lyric line, Song and lyric, Song or Artist.
- Discord & sharing: with no relay set, Listen along's Relay field is under More options.

### Removed

- Music video: the desktop player no longer lines up the video. Its film button, the video bar it opened, the arrow keys for it and Align… in the menu bar are gone. Video earlier / later and Tap to sync in the menu bar (and Settings) still set a video's timing, and a timing set before is kept.
- The separate "Library videos" framing: one Framing menu now covers YouTube and library videos. A library-only choice is carried over.
- Performance › "Low power visuals". Follow macOS Low Power Mode does the same job. If you had it on, your own wallpaper and frame rate come back as you chose them.

### Fixed

- Sung lines that start with a word like "Drop", "Hook" or "Bridge" and end with an ad-lib in brackets are no longer mistaken for section labels and erased (Iggy Azalea's "Drop it low and pick it up just like this (Yeah)" was missing).
- AirPlay and other apps: a browser video's song is read right in more titles. "Artist - Song - Karaoke Version" and "Song / Off Vocal" no longer keep a dash or slash at the end, "[MV] YOASOBI - Idol" names YOASOBI, fullwidth notes like "（Official Video）" are dropped, and the first dash of any kind ends the artist ("A — B - C" is A's "B - C").
- With Player set to **AirPlay** (as Karaoke sets it), Music, Spotify and the other players on the Mac itself are no longer followed through the system Now Playing: only AirPlay, and a karaoke video in a browser, are.
- Music videos: an artist whose name writes a symbol for a letter (Ke$ha, P!nk, A$AP Rocky) is matched with its plain spelling, so "Ke$ha - We R Who We R (Official Video)" is found for Kesha's song without picking it by hand.
- Visualisers: album colours now fade out with the wallpaper when the artwork goes (and fade in when it comes), instead of switching in one frame. A cover that changes again mid-fade carries on from the colours on screen.
- Looks: a saved Look is no longer lost when its word entrance isn't one this version knows; it comes back with Match the style.
- VoiceOver can move and resize the floating lyrics while you place them (Move left, right, up, down, Smaller, Larger).
- Search YouTube: VoiceOver reads out each search result ("12 videos found", no videos, too many searches, couldn't search). "Playing now" and "Same length as the song" are plain text under a result instead of badges.
- Scattered and Echo: a sung word's swell eases into its size limit instead of stopping dead at it.
- Scattered: words land softly instead of stopping dead as they arrive, at the same pace as before.
- Spoken: the column no longer jolts just after each word lands on fast lines.
- The faint next-word preview no longer steps up as a word starts, when words are sung less than 0.15 s apart.
- Cutout: the label no longer stutters as it starts to leave, or stops dead as it swings just past flat.
- Cutout no longer fills the log with "ignoring singular matrix" warnings.
- A song skipped mid-line no longer redraws the leaving line in the new song's layout. Each line leaves in the layout and type it was shown in.
- Changing the lyric layout cross-fades from the old layout over about a third of a second, instead of cutting.
- After a stalled frame (0.3–0.5 s), the lyrics land on the right time at once, instead of falling behind and racing to catch up.
- A short ad-lib at the end of a line no longer drops in brightness in one frame.
- The short-break cue no longer blinks at its peak, and a leaving scene fades all the way out instead of vanishing at 5 %.
- A kept title card keeps the cover's place while the cover is looked up, so its words no longer jump left and back right when the cover is slow. If no cover has come after 30 seconds, the words take its place, and a cover that comes later stays off the card for that song.
- Switching background and back within its fade no longer draws it twice or drops a layer that is still visible.
- The interlude orb's beat response, the scrolling unsynced lyrics and the end of long action words now run at the full frame rate.
- Translations are the same size in every layout. Scattered and Echo drew them about half as big again.
- Echo's repeats stay on screen on long lines, quiet down where a translation sits next to the line, and keep clear of a kept title card.
- Translations in mixed scripts lean (or don't) the same way every time.
- Mosaic: the huge word now eases into place instead of stopping dead and twitching back.
- Mosaic: words no longer brake as they slide up into the stack.
- Mosaic: the colour bar's word now arrives with the bar, printed on it as it wipes across, and the pale panel comes in with them. No more blank orange cards or faint words while they are sung.
- Mosaic: a quick word set letter by letter is spelled out while it is sung.
- Fable: focal and content words now fade in over a few frames instead of switching on at full strength.
- Torque: the thick edge grows in smoothly after a word lands, and words fade in without a hard stop.
- Torque: action words keep their shaded thick edge on the desktop (it showed flat white for the whole action).
- Torque: the focal word lands with one clean punch; a second, competing entrance no longer pulls its size back and forth. Hinge and Fable landings are cleaner too.
- Hinge: a swinging word's ink eases into full strength.
- Portal: older pills ease onto their smallest size instead of stopping at it.
- An action word no longer shrinks slightly while it moves and jumps back to size as it ends (Scattered and Echo).
- Spin no longer snaps part-way through when its line leaves mid-spin, and the word settles after the turn instead of bobbing.
- Shatter's flash fades in, Dip's squash no longer jerks, and word symbols settle in with one soft give instead of wobbling.
- Glitch's cuts hold evenly on a 60 Hz display.
- Hide follows the Action word strength and comes back up as its line leaves.
- Action-word phrases in other languages ("déjame ir") now move.
- Rush, Dark, Freeze, Sunlight, Moonlight and Free run in the reading direction for Hebrew and Arabic words.
- With Reduce Motion, Sunlight, Moonlight, Sparkle, Rush, Glitch, Free and Stretch each have a glow of their own.
- Dark no longer draws a grey box over bright pictures and wallpapers, and leaves a word's label or highlight card clean.
- Timing & sources: the source list uses the window's width instead of wrapping into a narrow column.
- The Song and Global offset sliders now run Earlier to Later, left to right, like the Earlier and Later buttons beside them.
- Layout tiles under the picture show their names, and long tile names wrap instead of being cut short.
- The welcome uses the same names as Settings (Custom Mix, GPU effects, Line patterns, Colour only, Avenir, Rounded), and says where floating lyrics are turned on.
- Earlier songs in the desktop player's queue are easier to read.
- VoiceOver: menu-bar switches say Off; the lyric card's sliders are named; Copy and Save results, the player's notes and search results are read out.
- One spelling for each action, in sentence case (Tap to sync lyrics…, Back to automatic, Copy link…).
- Shorter, clearer captions for music video timing, lyric sources, Reveal and preview, Star Trails and Visualisers.
- The desktop player's scrubber moves without a bounce, and follows Reduce Motion.
- A visualiser no longer stays black under Reduce Motion if its brightness limiter can't start.
- The Search and Queue shortcut explains why it does nothing while Show player on hover is off.
- Floating lyrics can be moved and resized from the keyboard while placing them (Nudge buttons).
- Echo's Repeats slider sits under "Layout fine-tuning".
- Settings › Music video no longer mentions Align, which was removed: timing is set with Tap to sync or the nudges. Found by the Windows port.
- Mandarin readings no longer put a space before punctuation ("nǐ, nǐ", not "nǐ , nǐ"; "nǐ hǎo, Baby", not "nǐ hǎo ,Baby"). Found by the Windows port.
- Action words: an action still moving when its line starts to leave (a spin or a float on the last word) settles over a third of a second as the line goes, instead of being cut off mid-motion.
- Hinge, Torque, Portal and Mosaic: a very long word (a German compound, a link) is drawn smaller to fit instead of ending in "…".
- Backing vocals: an ad-lib near the end of a line fades out with its line instead of vanishing at full strength when the line leaves.
- Visualisers: a bright, colourful cover no longer turns the lyrics dark for the first moments of a song, before the visualiser has measured its own brightness. Until then the lyrics stay light, as they already did over a music video.
- Echo: with a translation at the top or bottom of the screen, the line's repeats on that side fade back, so the translation no longer sits on reversed ghost text.
- Lyrics: a long translation under or over its line no longer makes the sung words smaller. The line keeps its size and the translation may reach past its edges; like the other placements, it is kept to two lines.
- Fable: a page no longer turns away before its last word has been sung, and the stage is no longer empty for a moment between pages. The old page holds until its last word ends and is gone just as the next page's first word lands (a fast line turns quicker, never with both pages on the stage).
- Mandarin readings are read in context: a character takes its word's reading (地上 dì shàng, not de shàng; 银行 yín háng; 了解 liǎo jiě), and 一 and 不 change tone as spoken (一起 yì qǐ, 一个 yí gè, 不是 bú shì).
- Settings › Romanisation & translation: the caption says Display is the only per-style choice; the Cantonese note says Language applies to every song; "Keep tone marks" is "Keep tone marks and accents", which is what it does; the translation captions mention machine translation and its rule.
- Japanese readings: the particle を is written "o", as Hepburn and Apple Music's own readings write it (it was "wo"), so saved and generated readings agree. A simplified Chinese character in a Japanese lyric (梦, 见) is read through its kanji form (夢 yume, 見 mi) instead of being left blank.
- Lyrics: with the song title card kept on screen, translations no longer run under it. Bottom-of-the-screen translations, the rolling layouts' translation band and a translation under the line keep clear of the card (a line lifts, or shrinks a little in Fable and Hinge, only as far as it needs to). Nothing changes with the card off or moved up.
- Lyrics: a translation at the top or bottom of the screen no longer overlaps the next line's while a line is held. The slot shows one translation; the held line's fades as the next line starts, and under Reduce Motion it is drawn once.
- Lyrics: in an LRC file, a row sharing a lyric's timestamp is its translation only when the file's second rows are in another language; in the lyric's own language they are a second singer's words, shown on the line as "first / second". A translation in a script you don't read (a Chinese translation for an English reader) is left out, as it already was for TTML lyrics, and no longer stops machine translation.
- Machine translation: a song with only a few source-translated lines (fewer than half) is machine-translated on its other lines, instead of a single stray translation switching it off for the whole song. Source translations still win on their own lines.
- Settings › Music video: the timing buttons' tooltips and VoiceOver names had earlier and later the wrong way round. **+** brings the video earlier (it skips more of the intro), as the menu bar's Video earlier does; **−** brings it later.
- Settings: "Wallpaper paused" over the Look preview sits on its own light (or dark) backing, so it reads on any wallpaper; it was 2.8:1 on a dark one in light mode.
- Desktop player: a song picked from search (or from history) that isn't in the playing playlist no longer stops after its album. Lunalyr Queue now carries on with the rest of its album and then the artist's other songs in your library, album by album; a song with no album, or the last one on its album, carries on with the artist too. It plays on its own only when nothing else by that artist is in your library, and the note over the player says which. A catalogue result is now hidden when the same song is in your library, even with a "(feat. …)" or "Remastered" tag on one of them, so the library copy, which can carry on, is the one you pick.

## [2.2.0] - 2026-11-17

### Added
- **Pick a typeface in the welcome.** A new step after Pick a look shows the sample line set in SF Pro, Avenir Next Condensed, Charter, Rockwell and SF Rounded (and Manrope once it has loaded), none of which needs a download, with the default chosen. The choice sets the typeface of both the Desktop and the Floating lyric style. It can be changed later in Settings › Look › Text. Tiles have VoiceOver names and the selected state, and the step follows Reduce Motion.
- **Each monitor has its own look.** Pick a monitor at the top of the Look pages (**Monitor: Pro 27Q-10**, numbered when two share a name) and everything below changes that monitor only: its wallpaper type and options, its animated covers, and its two lyric styles, Desktop for the lyrics on its wallpaper and Floating for its floating window (text layout, typeface, colours, size, readings, highlights, word symbols and action words, Animation). The picture is drawn at that monitor's shape. **Shows** beside it picks what the monitor shows (Desktop lyrics, Floating lyrics, Both or None). The **…** menu has **Copy to All Monitors…** and **Same on every monitor**, which makes every monitor show the picked monitor's look until it is turned off (each then keeps that look). On first launch every connected display keeps today's look; a display plugged in later starts as a copy of the main display's. Applying a Look changes the picked monitor. Lyric timing, sources, readings sources, General and Performance stay the same everywhere, as do the music video's sources and "Show the video on", system audio, the floating window's size and place, beat punch and Star Trails' sky (one shared simulation), and the title card's position. Two monitors with the same look still share the lyrics, timing, audio analysis and cover colours, and readings are worked out once per way of showing them.
- **Desktop and floating lyrics at once, chosen per display.** Each display picks what it shows: Desktop lyrics, Floating lyrics, Both, or None (wallpaper only). Every display set to Floating or Both gets its own floating window, placed and sized on that display. The desktop lyrics draw in the Desktop style and the floating lyrics in the Floating style, both live at the same time; Settings picks which style it is editing. On first launch each display keeps the look it had: with Floating chosen before, its display floats and the others show the wallpaper alone; a display plugged in later starts with Desktop lyrics. The menu bar's Floating switch turns floating lyrics on for the display with the menu bar, or off everywhere.
- **The floating song title card is its own window.** With floating lyrics, the song title card (cover, title, artist and album, as on the desktop) floats in a small window of its own instead of a row inside the lyrics, which no longer keep room for it. It starts just above the lyrics, centred on them (a title row moved before starts in the same place), and can be dragged anywhere on its display and resized with Edit position or on the Settings picture, separately on each display; made small, it becomes a single line. **Show the song title card** under Text › Shown with the lyrics turns it off; **Reset Title Position** puts it back.
- **Look ahead in the queue.** While Apple Music plays, Lunalyr reads its Up Next (through a small helper library run by the system's perl, which may read macOS's media queue) and, after the playing song's own lookups, looks the next three songs up one at a time in the background: lyrics, the music video's YouTube ID and shape when the music-video wallpaper searches online, and the catalogue cover. When one of them starts, its lyrics and video come from the cache. Musixmatch is still asked once per song: a look-ahead counts as the song's request, and a song that starts mid-request waits for it. One song only on battery; nothing in Low Power Mode or offline. On by default in **Settings › General › Music players › More options**; see PRIVACY.md.
- **Music video timing from captions.** A YouTube video's captions (the uploader's in the lyrics' language, else YouTube's automatic ones) are always loaded unseen by its own muted player and matched with the song's timed lyrics; when at least five lines are found, most agree within half a second and no other timing fits nearly as well, that sets the video's timing, shown as "From captions", over the estimate. Your own timing for the video (a tap, nudge or Align from the desktop player's film button, the menu bar or Settings, including timing saved before) always wins: it is saved for that video, kept every time it plays, and captions never undo it; Reset forgets it so the timing from captions applies again. Without your own timing or usable captions, the estimate is used as before. What caption sync decides (captions fetched or not and why, lines matched, the offset, applied or refused) is written to the system log (subsystem local.verso.custom, category sync), counts and offsets only.
- **Word symbols.** When a listed English word is sung, a small monochrome symbol appears beside it in the word's own colour (love a filled heart, night the moon and stars, money a dollar sign: 37 words on 20 symbols by default). It fades in over 0.3 s from the word's onset, leaves with the word, and is set beside the word from the line's first frame so lines never reflow; Portal keeps its own pill pictures and shows a symbol only for listed words it has none for. Words match whole, in any case, without punctuation or apostrophes, with simple plurals and -ing / -ed forms (stars, raining, lovin'). A line shows at most two symbols and the same symbol only once. Every layout, floating lyrics and lyric cards show them; songs with only line-synced lyrics show neither feature, and bracketed backing vocals never take a line's symbol or action.
- **Action words.** A listed action word moves once as it is sung, on top of its layout's entrance, for 0.6–0.9 s: spin turns, float and fly drift up and hover, fall and drop dip, shake and shiver shake, jump and bounce hop, grow and rise swell, shrink draws in, fade and vanish dissolve, burn and fire flicker warm, freeze and cold take a frost tint. One action word a line; the motion never moves the word's place in the line and always returns it exactly to rest. Tints multiply the word's own colour, so dark lyrics stay dark. With Reduce Motion the word only glows briefly in its own colour.
- Both are on by default, in **Settings › Lyric style › Word symbols** and **Action words**, each with an editable word list (word → SF Symbol, word → action) and Restore Defaults. Search finds them by emoji, symbol, icon, action, animation or spin.

### Changed
- **Layouts carry on from line to line.** Lines sung less than 2.4 seconds apart (the pause that brings up the instrumental-break dots) now play as one run, and the stage keeps moving through it instead of starting again at every line. Torque's column turns on from one line's last face into the next line's first; Hinge's last page turns over onto the next line's page, on one spine in the middle, instead of the book closing and a new one sliding in; Portal keeps one column for the whole run and its trail climbs away as the next line's first pill takes the live pill's place; Echo's repeats drift on one path. These layouts hold a finished line until that hand-over rather than clearing it a moment after its last word; its translation leaves as the hand-over starts. After an instrumental, a switch between word and line timing, or a longer pause, the motion settles and starts again as before. Runs are worked out once per song from the lyrics, so a seek shows the same picture as playing through. Reduce Motion is unchanged.
- **New defaults for new installs.** A new install starts with the owner's own settings. The wallpaper is the Star Trails visualiser in the album's colours, with system audio response at high sensitivity and stronger beat punch. Lyrics are in SF Pro at 1.5x, with Custom Mix layouts that rotate, sung-sweep colour with the album highlight, scattered backing vocals, and the song title kept on screen. The lyric card is a landscape GIF in Fable, the frame rate is 60 fps, it goes to colour only on battery, and it shows the title and artist when a song has no lyrics. A new install's Floating style starts as Hinge with pastel colour and Editorial type. **Existing installs keep every default they had:** on the first launch of this version, the old default is written for each changed setting that was never set. Nothing that sends data off the Mac is turned on: YouTube search and Discord status stay off. Lyric translation is now on by default, because it runs on this Mac with Apple's Translation and only uses language pairs already installed. System audio still waits for macOS's permission prompt, which a first run no longer starts before the welcome has finished.
- **SF Pro is the default typeface.** It is the system face, so the lyrics appear in it from the first song, with no download. Manrope came from Google Fonts on first launch, and until then the lyrics showed in the song's genre face. Existing installs keep Manrope.
- **The menu-bar panel acts on its own monitor.** Opening it from a monitor's menu bar makes that monitor the one being edited, so its Look switcher, wallpaper rows and Layout row ("Custom Mix · Hinge") act on and report that monitor (Settings follows). With Same on every monitor on, they act on every monitor.
- **Music videos show sooner.** Shown whole or with the ambient glow, a YouTube video appears as soon as it plays instead of after 5 s; while YouTube draws its title, pause button and bottom bar over its first seconds (and after a pause or seek), those strips are covered with the video's blurred still, feathered into the picture. From the second change of video on, the next video switches inside a YouTube player already loaded (the one from two songs before, kept paused for up to 15 minutes) rather than loading a new page: first frame in 0.8–1.1 s instead of 1.9–2.4 s. A player that failed, or was let go after a long pause, still gets a new page.
- **Settings is reorganised into nine pages.** Lyric style is now Text and Animation; Music players, Menu bar & shortcuts and About move into General. Each section shows its everyday controls and keeps the rarer ones under **More options**. Every setting and value is kept.
- **Choose the thinking orb's style.** Lyric style > Instrumental breaks has an Orb style picker (Listening, the existing look, by default; Searching, Solving, Working, Weaving, Connecting, Composing, Shaping, Breathing, or Mix) with a small live preview that only moves while Settings is on screen and stays still with Reduce Motion. Mix picks one style per break and never the same one twice in a row. The music moves every style, though only Listening deepens its wave. In the last 2 s every style still tightens, brightens and turns into Breathing. Each lyric style (desktop and floating) keeps its own choice.
- **A thinking orb in place of the three interlude dots.** During an instrumental break the lyrics now give way to a dotted thought-orb, ported from Jakub Antalik's MIT-licensed [thinking-orbs](https://github.com/Jakubantalik/thinking-orbs) (its *listening* state: a waveform rolling through rings of dots on a slowly turning sphere), drawn in the lyric colours (the colour the dots had and its neighbours in the palette, or the album accent with Static white). Near dots are the strongest; far ones fade toward the wallpaper. As the next line nears, in the last 2 s, the orb tightens and brightens and turns into the library's *breathing* ring, then shrinks and fades into the next line's first word as before. With audio capture on, the dots follow the music: louder passages deepen the wave, swell the dots and turn the orb a little faster, and beats pulse the dots larger and brighter (smoothed: 60 ms rise, 250 ms fall); without it the orb keeps its own motion. It grows in over 0.5 s, is sized from the layout's type size (with the library's small design at the smallest sizes), follows dark lyrics (deep dots with a light halo on light wallpapers), strengthens with Increase Contrast, and with Reduce Motion holds a still frame. It shows in every layout and in floating lyrics, and runs only while a break is on screen. The setting is now **Show a glowing orb during instrumental breaks** (Lyric style); your choice is kept, and searching "dots" still finds it. thinking-orbs' licence is in About and the bundled licences.
- **Stronger word presence, as on Windows.** Words arrive, hold and leave more clearly. In Scattered, Constellation and Echo, entrance travel, turn, pop and blur are 80% stronger. Soft focus also rises into place and grows from a little smaller. A sung word swells and drifts 70% more, though never past its room, and glows 35% more. As a line leaves, each word rises, shrinks, tilts and blurs 80% more. Spoken, Cascade and Cutout get the same stronger entrances, and the word in focus holds its size and tilt more strongly. The faint next-word preview doesn't rise, and the blur on words further back is unchanged. In Hinge, Torque (its thick edge included), Fable and Mosaic's big words, each word now arrives from slightly below, smaller and soft, swells a little while it is sung, and lifts and softens as the line leaves. This works together with action words. Portal's pills and Mosaic's letter-by-letter words keep their own motion. All of it is drawn on top of the layout, so no word moves from its place and no line is set at a different size. Reduce Motion is unchanged.
- **Lyric timing in finer steps, and typed.** Earlier and Later (in the menu-bar panel, Settings, the shortcuts, links and Shortcuts actions) now move this song's lyrics 0.05 s instead of 0.1 s. Where the panel and Settings show the song's offset you can now type it: Return or leaving the field sets it, Esc puts the current value back. It takes an optional sign, a decimal point or comma and an optional unit (s, sec or ms, so "350ms" is 0.35 s), rounds to hundredths and accepts up to ±30 s; anything else is ignored. Positive still means the lyrics come in earlier.
- **The song's opening title stays when no lyrics are found.** Once the lookup finds nothing, the title card enters as usual (full, or compact for a song joined more than 2.5 s in) and stays for the rest of the song; after 30 s held it eases over 2 s to 55% strength and rests there. If lyrics turn up later it leaves from that moment with its ordinary exit (0.7 s, or 0.45 s compact), never before it has settled. Pausing holds it; a new song starts afresh. With **When none are found** set to **Show title and artist**, the staying card takes the place of the centred title and artist (which still shows when the opening title is off). Reduce Motion fades it as before.
- **Dark lyrics on light wallpapers.** Where the wallpaper behind the lyrics is light, the lyrics turn to deep versions of their colours (deep teal, plum and so on; a deep charcoal for Static white and for words not yet sung in Sung sweep) at 3:1 or better (4.5:1 with Increase Contrast), instead of being lifted to near-white over a dark shade. The switch eases over 0.6 s and has hysteresis so a wallpaper near the line doesn't flicker. Shadows under the type become a light halo, glows turn light, and the automatic dark backing behind the lyrics fades out. Every layout and colour mode follows it; floating lyrics keep their own dark backdrop and light text.
- **Remembering a style for a song or artist now saves the typeface too**, including a Google or installed family, and puts it back whenever that music plays. The general typeface is left as it is. Styles remembered before this keep using the general typeface.
- **Sung sweep gives each word its own colour.** As words are sung they fill with colours stepping smoothly through the cover's colours (or your custom colours, when set) along the line, moving on slowly from line to line, instead of one colour for every word. Unsung words stay white, and the readability rules are unchanged.
- **The menu-bar panel no longer has Wallpaper › or Scene ›.** Choose the wallpaper type and the visualiser scene in Settings › Wallpaper (Looks in the panel still change the wallpaper with the rest of a look). The panel gains a **Discord status** switch; everything else in it is as before.
- **Match the music is now called Custom Mix** everywhere it appears: the wallpaper type, the layout, the GPU effect and pattern choices, Looks and remembered styles. Your settings are kept.
- **The word-entrance option Custom mix is now called Mixed entrances**, so it no longer shares a name with the Custom Mix layout. Your choice is kept, and searching "custom mix" still finds it.

### Removed
- **The Editorial and Constellation + Editorial layouts.** Wherever either was chosen (the layout, a style remembered for a song or artist, a saved Look, the backing-vocal layout or a lyric card), Constellation + Editorial becomes Constellation and Editorial becomes Scattered. **Add Editorial typography** (Lyric style › Shown with the lyrics) still mixes in the second typeface on any layout. New installs start on Constellation.
- **The Broadside layout.** Wherever it was chosen (the layout, a remembered style, a saved Look, Custom Mix's rotation, a lyric card), it becomes Hinge, the other bold layout of big, heavy type built word by word. The built-in Poster Look now uses Hinge.

### Fixed
- **Displays rows stay on one line.** In Text › Displays each display's menu sits on the same line as its name; a long name such as Built-in Retina Display is cut short instead of pushing its menu onto a second line.
- **Floating lyrics are no longer cut off at the edges of their box.** In a small floating window, words, highlight tiles, Portal's pills, glows and action-word effects (spins, hops, drips, dust) were clipped where the box ended. The box still decides where the lyrics are laid out, and a line too wide for it is still scaled down to fit, but everything drawn may now spill past it: the window reaches 160 points (or 1.5 times the text size, if more) beyond the box on every side, see-through and taking no clicks, so the app underneath still gets them, in Edit position too. The shade, dragging, resizing, the Place presets, the saved positions and the Settings preview all still mean the box.
- **Hinge's first line no longer shows twice as a song starts.** When Music reported where a new song really is (2–3 s in) just as a short first line was finishing, the lyrics judged that line already gone, though Hinge's book was still closing on it for a moment longer, and cross-faded a copy of the line entering over the one leaving. Lines now count as on screen until the slowest layout has finished taking them off (1.5 s after their last word), and up to three earlier lines are checked, so the lyrics re-time in place instead. A trace of the first 10 s of each song (subsystem `local.verso.custom`, category `songstart`) now records each lyric layer made or let go, each scene fading in or out, each time jump, the cover's colours landing, each background cross-fade and each wallpaper or floating window made, shown or hidden, in case a doubled line is still seen.
- **Sung lyrics no longer show twice for a moment.** When the playback position moved while a line was on screen (Music reporting where a new song really is a couple of seconds in, a song offset change, a nudge, a small seek), or a better lyric source re-timed the same lines (Kugou or Apple Music's own lyrics a few seconds into a song), the old and new scenes cross-faded with the same words in both, each at its own point of its motion, so the line looked doubled for about half a second. A change that keeps the same lines on screen now re-times them in place; a seek or a source showing other lines still cross-fades, and the same lyrics coming back after the song's lookup ran again pick up where they were instead of fading in over themselves.
- **Highlights now leave as one smooth object.** Cutout · Highlight tiles, Cutout's labels and Portal's pills used to fade out in two pieces. The tile dropped fast from its first frame, and for a moment you saw dark text on a grey, half-faded box. Then the word snapped to its own colour in a single frame. In Scattered, Constellation and Echo the tile was gone before the word started to leave. Lines whose end is the next line's start held their highlighted words back until the next line was drawing over them, then cut them off part-way out.
  - Now the tile and its word leave together over 0.42 s, eased in and out. The tile fades, shrinks 6% about its centre and softens a little. Where the word stays (Spoken and Cascade), its colour eases back to its own over several frames instead of switching in one.
  - In Scattered, Constellation and Echo, a highlighted word leaves with the rest of its line and takes its tile with it.
  - Cutout's label never lifts away faster than 0.42 s after the next word starts.
  - Portal's pills, their outlines and their words fade, shrink and soften as one over the same eased 0.42 s as the line leaves.
  - Mosaic's big tiles leave on the same eased 0.42 s curve. Before, they dropped about a seventh of their strength in the first frame.
  - In every layout, a highlighted word and its tile fade as one layer, so the word never shows through a half-faded tile.
  - Torque's fade now eases out to nothing, so a face no longer drops its last third in one frame. Its turn still accelerates away.
  - With Reduce Motion, highlights only fade, on the same curve.
- **The song's title no longer shows twice at the start of a song.** When the lyrics took longer to arrive than the title card took to start (often the case with Music, which reports where a new song really is a couple of seconds in), the card shown while the lyrics loaded and the lyrics' own card cross-faded for about half a second, two titles stacked, often of different sizes. The card already on screen now carries on as the only one and leaves in time for the first line.
- **Album drift, Custom gradient and Music reactive** now lift each word's colour for readability the way the line colour and Sung sweep already did: to 3:1, or where that would turn the colour white, to the most colourful tint that still reaches 2.5:1. On light wallpapers where even 2.5:1 needs near-white, words stay near-white.
- **Sung sweep in Torque, Fable and Portal** keeps a word's colour once it has been sung, as every other layout does; those three turned sung words back to white as the next word began.
- **Constellation now uses the screen at any shape**, from 16:9 to 21:9 ultrawide and the small floating window, instead of drawing the same compact cloud everywhere. Rows wrap wider on wide screens, words in a row spread out and rows part, all inside three quarters of the lyric area, so nothing overlaps or reaches the edges.
- **Taking a layout out of Custom Mix now takes effect for songs with a remembered style.** While the layout is Custom Mix and its rotation is on, a layout remembered for a song or artist that is no longer in the mix is passed over for the rotation's pick. The remembered colour still applies, and the memory is kept.

## [2.1.0] - 2026-11-14

### Added
- **New Settings and menu-bar design ("On the picture").** Settings opens on a large live picture of your desktop: choose Wallpaper, Lyric style or Animated covers above it, or click the wallpaper or the lyric line on it, and the column beside it shows only that thing's settings. Wallpaper types and the 15 lyric layouts are now pictures you click, typefaces are shown in their own face, and dragging the handles around the lyric line sets Lyric size. With nothing playing the picture shows a sample, marked as one; with lyrics floating it shows them over other apps. The other pages are plain lists without boxes, and Timing & sources puts this song's tools apart from the settings for every song. Every setting is where search finds it, with the same keys as before.
- **Looks:** Matched, Quiet, Night drive, Poster, Star chart and Collage each set the wallpaper type, layout, typeface, entrance and highlight together; change any of them and the Look shows as edited. Save as Look… keeps your own, which you can rename or delete. Choose them in Settings or in the menu-bar panel.
- **The menu-bar panel** is a short menu: the song and its controls, the line being sung, the Look switcher, lyric timing, Wallpaper and Player choices, Pause, Hide lyrics and Floating switches, and Open Lyric Card…. It grows with its content and only scrolls on the smallest screens.
- The first time Settings opens after launch, Lunalyr's liquid-glass logo plays while it builds (about half a second), then fades into Settings; never a wait of its own, skipped with a click or Reduce Motion.
- The welcome opens with Lunalyr's logo forming as a drop of liquid glass (made with ReactDrops' Liquid Glass Logo from Lunalyr's own logo; silent). It plays once, then the wallpaper preview fades in; Reduce Motion skips it.
- Music video: "Show the whole video" (Settings › Wallpaper › Music video, separately for YouTube and library videos). The video's width is matched to the screen's, with no extra zoom, so nothing is cut from its sides (a squarer 4:3 video loses a little of its top and bottom), and the space above and below shows a blurred, darkened copy of the video's still or the album cover instead of black bars; a YouTube video made in another shape (4:3, or cinema-wide) is shown without the bars YouTube's player adds (its shape comes from YouTube's oEmbed, which receives only the video's ID). A YouTube video appears about five seconds after it starts playing (and after a pause or a jump), once YouTube's title, buttons and logo have faded; its still or last frame shows until then. "Fill the screen" stays the default.

### Changed
- Settings, the menu-bar panel, the lyric card window and floating lyrics follow the design guide (docs/DESIGN.md): cards have no borders in Calm (they come back with Increase Contrast), section headers are in sentence case in both looks, captions sit right under their control and are never cut off mid-sentence, the wallpaper tiles all show their full names ("Your wallpaper" no longer reads "Your wal…"), the sidebar icons lose their badges, and floating lyrics' edit mode uses the desktop player's white controls. Everything works as before.
- The desktop player comes up only when the pointer rests on the middle of the screen where the card will be (the card plus 24 pt), and stays up while it is within 56 pt of the card, instead of the middle 30 % of the screen and a 780-point square.
- Sung words are no longer underlined.
- The song-start title card glows softly in the album's colour, and the short bar above the title is gone.
- Torque and Fable are redesigned around phrases. Torque is a turning column of heavy extruded type: each phrase is one tipped face, the column turns a quarter to the next face as it is sung, the phrase's main word is wrung into place with a punch, other words twist in less and small words simply appear, quick runs rise together and held words are wrung tighter; nothing sways once landed. Fable sets each line as a storybook page, one phrase a row, in the line's shape (arc, stair, wave or block): main words pop up or drop in, other words hop into place, small and held words are written in, and long lines turn the page by phrase. Fable no longer draws stars, brackets, rings, tiles or underlines.
- Portal keeps its pill and burst, and now keeps up with fast songs: every word shows on its sung time, a quick run of words shares one burst, and pills never stack or get pushed off the stage. A word set in syllables (beau·ti·ful) or an unspaced Japanese or Chinese line is one pill per word. The pill varies its shape from word to word, and its symbol now means something: a heart for "love", a house for "home", a phone for "call"; other words get an occasional ornament, never the same one twice in a row.
- Scattered, Editorial, Constellation, Constellation + Editorial and Echo each have their own composition now: one focal word per line set larger, Scattered's rows step loose of each other, Editorial sets a small kicker over a headline word in the second face on a fixed left edge, Constellation spreads its stars wider apart with visible links, Constellation + Editorial hangs its satellites around a central word, and Echo's repeats recede in clear steps above the line and reflect below it.
- Spoken, Cascade and Cutout: words already sung step back so the sung word leads; Cascade is a steady flush column with clearer large and small sizes; Cutout's labels get more room, scale with the type and stay clear of the top of the stage.
- Broadside builds its line centred, keeps little words as labels riding their big word, and fades words out whole inside a 5% margin instead of cutting them at the edge; a big word is always in view.
- The desktop player looks calmer: the album's colour is one flat tint instead of three layered gradients with a shining rim, borders are gone (they come back with Increase Contrast), labels are in sentence case ("Apple Music", "Queue", "Library") instead of spaced capitals, type uses three weights, small grey text is easier to read on bright wallpapers (the card's deep album shade is a little darker), and presses and the record settle without bouncing. Everything works as before. Section headers in the menu-bar panel and the Settings sidebar, and the artist on the song's opening title, are no longer in capitals. A design guide for the whole interface is in docs/DESIGN.md.
- Onboarding is reworked: it opens on the glass logo over the whole window (click or press Return to skip), shows short recordings of the real desktop, readings and floating lyrics, and has shorter copy, every title in the same place, the lyric layouts to pick from live beside the wallpaper, and two new steps, Music videos (fill the screen or show the whole video, and whether to search YouTube, off by default) and Extras (the desktop player, floating lyrics and the Discord status, off by default). It asks for player access exactly as before.
- Hinge redesigned as an open book: each phrase is a page of heavy caps, its main word bursting in huge and swinging open on the spine, small words along the page; pages turn at each phrase, and at the end of the line the book snaps shut on its spine and slides away, handing its motion to the next line. Broadside stays as it was.

### Fixed
- A word stepping back once it has been sung no longer jumps or snaps. The voice's intensity, which sizes and moves the word being sung in Scattered, Editorial, Constellation, Echo, Spoken, Cascade and Cutout, now eases in and out of a held note instead of switching (the word in front jumped by up to 3% as it handed over to a held note and again as that note stepped back), and no longer steps as a word joins a rolling stage. Spoken, Cascade and Cutout ease their two steps back, and Spoken's sideways fan, so a fast line no longer sets a word off at full speed. Torque's column runs up to speed as it turns to the next phrase (it set off at about 15 degrees in its first frame). Mosaic's word cross-fades into the stack over at least 0.1-0.2 s (it blinked over two to five frames), and Mosaic's stack and Broadside's strip start fading old words gently. The last rolling word's fade no longer drops to 12 or 24 fps for its final quarter second.

## [2.0.2] - 2026-11-13

### Fixed
- NetEase Cloud Music (and AMLL, which finds songs through it) found nothing after the first song: NetEase's tracking cookie, sent back with later searches, made it answer with unrelated popular songs. Lunalyr no longer sends or keeps NetEase cookies.
- Lyrics+ answers timed only by line (Apple Music has no word timing for some songs, such as "Pleaser" by Wallows) were thrown away as "no lyrics". They are now kept as line timing, and still rank as Apple Music's lyrics.
- Japanese, Korean and Chinese songs listed under an English title (such as "Racing into the Night" by YOASOBI, for 夜に駆ける) could show the English version's lyrics, because a match under the English title stopped the search under the original one. When the artist sings in Japanese, Korean or Chinese (by the genre, the artist's or album's name, or the artist's country on MusicBrainz, once known: it is asked in the background the first time an artist plays, so no lyrics wait for it), Lyrics+, LRCLIB and the other services are now searched under the original title too, and lyrics in the song's own language win. The original title is found more often: Apple's catalogue is searched in Japan too, and lengths may differ by up to 2%, as for matching recordings. Songs by other artists no longer look up an original title at all.
- Lyrics chosen automatically are looked up again once, as the choice may now differ.
- Instrument and role credits in a song's opening or closing credits ("吉他：蔡科俊Again", "和声：周杰伦", traditional Chinese, Japanese and Korean labels such as ギター or 편곡, and "Mixed by", "Guitar" and the like) now show in the background instead of as sung lines, and a first line that is only the artist or the title ("周杰伦") is no longer shown as a lyric. Lines that are sung with a colon in them ("爱情：不是这样", "Note: I love you") stay lyrics, and credits no longer count when sources' words are compared.

## [2.0.1] - 2026-11-13

### Added
- Update reminders: when a new version is out, Lunalyr's menu-bar icon turns into a violet circle with a down arrow, and clicking it opens the panel with "Lunalyr x.y is available", **Update…** (Sparkle's window, with what's new) and **Later** (back to the usual moon until the next day's check). Settings › General says an update is waiting too, with **Update…** in place of Check for Updates….
- Settings › General › "Check for updates automatically" (on by default).

### Changed
- Lunalyr now checks for updates once a day in the background, including on existing installations, without asking first. It still never downloads or installs an update until you choose to, and sends no system profile. See PRIVACY.md.

## [2.0.0] - 2026-11-13

### Added
- A new opening title: as a song starts, its title (in your lyric font), artist and album appear low on the left like a music video's title card, beside the album cover, with a reading under Japanese, Chinese or Korean titles. It leaves before the first line is sung, is shorter or skipped when singing starts straight away, and is brief for a song joined part-way. Floating lyrics show a smaller one in the middle. Settings › Lyric style › "Show the song title at the start" and "Show the album cover" (both on by default). It replaces the old "Title - Artist" line in the background; credits now follow it.

- Floating lyrics: Settings > Lyric style > Show lyrics now offers "Floating over apps" (or the Floating button in the menu bar, `lunalyr://floating`, or the Shortcuts action). The lyrics then show in a see-through window over every app, full-screen ones too, instead of on the desktop, with their own style, size and shade, so changing one never changes the other. Pick a place on the little screen in Settings (corners, centre, below the menu bar, above the Dock) and a display; clicks pass through, and Edit position lets you drag it or its corner, then Done locks it again. It hides when nothing is playing or a song has no lyrics, and fades while the pointer is over it.
- Music video: Search YouTube… (in the menu bar next to Open video on YouTube, and beside the YouTube link in Settings) shows YouTube's results for the playing song, with thumbnails, length, channel, views and age, and marks the video playing now and uploads as long as the song. Edit the search to find lyric videos, live takes or covers; click one (or choose with ↑ ↓ and press Return) to use it for the song. Back to automatic lets Lunalyr choose again. Nothing plays in the picker.
- Music video: line the video up by dragging it. The film button beside the desktop player's seek bar (or Align… next to Video earlier/later in the menu bar) turns the seek bar into the video's own bar, with the song shown inside it. Drag while the song plays until the picture matches the music; let go to keep it for that video. Drag down (or hold ⌥) for tenths of a second, ← → move it 0.1 s (⇧ 1 s), Esc puts it back, Reset forgets it. Video earlier/later and Tap to sync change the same timing.
- Lyrics for another version of the song (Live, Remix, Acoustic, Sped Up, Edit, Instrumental and so on, in English, Chinese, Japanese or Korean) now rank below timed lyrics for the version playing. They are never rejected, so they still show when nothing else is found, and the source list says "other version (Live)". Remasters, credits and deluxe editions count as the same recording, and a tag the album carries is not held against a match.
- When several services give the same words, Accuracy first prefers that match among the other sources, and the source list says how many agree. LRCLIB's word timing loses its lead only when two other services agree on timing it disagrees with.
- NetEase, QQ, Kugou and Kuwo search again under an artist's Chinese, Japanese or Korean name (from MusicBrainz) when the library's name finds nothing. One request per artist, remembered for 30 days. Timing & sources > "Search under other names" turns it off.
- Japanese songs that Apple Music lists under an English title ("Racing into the Night" for 夜に駆ける) now show their Japanese lyrics, not the English version's. A title without "English Version" (or "English ver.", "(English)", "Eng ver."…) is taken to be the original: an English version, or English-only lyrics when the song's other lyrics are Japanese, ranks below as another version. A title that does say "English Version" prefers English lyrics. When the listed title finds nothing usable, services search again under the Japanese title, read from Apple's catalogue (only the title and artist are sent, remembered for 30 days). Music's own lyrics still come first.
- Music's own lyrics are found for more songs: when no album is reported, or the album is a single, EP, deluxe or remastered release. The exact album still wins, and live albums and other lengths still do not match.

- The desktop player has a seek bar again, under the covers. Click or drag anywhere on it; it thickens while you use it, and the seek happens once, when you let go (Esc cancels). Hovering shows the time and the lyric line at the pointer, with small ticks at line starts and gaps between sections. Dragging snaps gently to the start of a line (hold ⌘ to turn that off), and moving the pointer away from the bar while dragging slows it down for fine scrubbing (or hold ⌥). The wallpaper's lyrics follow the drag on that display. Clicking the time on the right switches between time left and the song's length. Radio shows LIVE, adverts and songs that can't be scrubbed show a plain bar.
- Keys for the desktop player after clicking it: Space plays or pauses, ← and → move 5 s, ⌥← and ⌥→ move by lyric line, ⌘← and ⌘→ change song, 0–9 jump through the song, ⌘F or / search, ↑ ↓ and Return pick a search result, Esc goes back.
- On a Force Touch trackpad, a light tap is felt when the seek bar snaps to a line or reaches either end.
- Double-click the playing cover in the desktop player to bring its app forward.

- A small confirmation under the menu bar, on the screen with the pointer, for actions taken where the wallpaper can't be seen: global shortcuts, Shortcuts actions, `lunalyr://` links, listen-along joining and ending, and anything done while the wallpaper is paused or covered. It never takes focus or clicks and is left out of screenshots. Shortcuts actions now say what they did.
- Listen along: the menu says "Reconnecting to …" while a dropped connection is retried, keeps a note when following ends (with Dismiss), and says when sharing is waiting for music or can't reach the relay. Copy Link confirms with "Copied".
- `lunalyr://` links: `lunalyr://join/<room>` listens along with a room (only with a relay set, and only after you say yes), `lunalyr://toggle` shows or hides the lyrics, `lunalyr://card` makes a lyric card, `lunalyr://settings` opens Settings. Anything else is ignored. The web listen-along page has an "Open in Lunalyr" link on wider screens.
- Shortcuts actions: show or hide lyrics, lyrics earlier or later, next layout, make a lyric card, pause or resume the wallpaper, and open Settings.
- Tap to sync for lyrics: choose Tap to Sync Lyrics in the menu-bar menu (or the Lyric timing section of the menu-bar panel), then press any key each time a lyric line starts. After four taps that agree, Lunalyr sets this song's lyric timing for its lyric source, says so on screen, and offers Undo. Stray taps are ignored, Esc stops, and it gives up on its own when the taps stop.
- New global shortcuts, off until switched on in Settings > Keyboard shortcuts: Tap to sync lyrics (T), Music video on or off (V) and Next visualiser (N), with the same modifier keys as the others.
- Translate lyrics on this Mac (Settings › Romanisation › Translations, macOS 15 or later, off by default). When a song’s lyrics have no translation and are in a language you don’t read, Apple’s on-device Translation translates them into your language (or one you pick), shown in the usual translation band. Each song is translated once and cached; a lyric source’s own translation always wins. Language downloads are asked for only when you turn it on or press Download.
- Listen-along relay (`relay/`): a Cloudflare Worker with one Durable Object per room that passes the host's song, position and lyric timing to up to 50 listeners, following `relay/PROTOCOL.md`. It runs on Cloudflare's free plan; `relay/README.md` explains how to deploy your own and where its URL goes in Lunalyr.
- A web listen-along page at `/listen/<room>` on the relay: the host's song, cover and lyrics with the current line lit, and a "Start listening" button that plays the song in Spotify's embedded player in time with the host. It links to Apple Music, YouTube Music and song.link as alternatives, and works on phones in light and dark.
- More music sources. YouTube Music, SoundCloud and Amazon Music playing in Safari, Chrome, Arc, Brave or Edge, read by running a small script in the music tab (Settings > Music players > Follow web players in browsers, off by default). This needs the browser's "Allow JavaScript from Apple Events"; when it is off, Lunalyr says how to turn it on in that browser and never changes it itself. Only tabs on the services' own addresses are read (music.youtube.com, soundcloud.com and Amazon Music's country sites, over HTTPS); a tab that only mentions one in its address is never sent a script. Play/pause, next, previous and seeking work through the page's own buttons, in the tab being followed (found again by its id, and checked to still be that service), and nowhere else. With several music tabs, the one playing is followed, and stays followed while another starts; a tab that stops answering is skipped without holding up the others.
- VLC, Swinsian and VOX for music files on this Mac (Settings > Music players > Follow VLC, Swinsian and VOX, off by default and shown only when one is installed; each can also be chosen alone). Lyrics are looked up from the title, artist and length as for the others; VLC's title line ("Artist - Title") or the file name is split into title and artist. Leading track numbers ("01 Song", "1-03 Song") are dropped, while titles that start with a number, such as "99 Luftballons", keep it.
- The desktop player's switch shows only the players that are installed, open or playing, and a web player under the service's name. Players without a queue or search show just the song playing.
- Listen along: with a listen-along relay set (Settings › Share, empty by
  default, which hides all of it; https only, except a relay on this Mac),
  "Let friends listen along" shares what you play: the song, play and pause,
  the position, your Discord display name while Discord is on, and, with
  "Share lyrics with listeners" (on by default), the lyric lines with their
  timing. Anyone with the link or code can read these, as Settings says.
  Sharing never sends titles to Apple. Friends with Lunalyr follow on their
  own Spotify (any song) or Music (songs in their library), in time, and get
  their shuffle back when they stop. Joining from Discord or with a code or
  link in the menu-bar panel first asks "Listen along with …?"; nothing
  connects or plays until they accept. Pausing, a media key, unplugging
  headphones, sleep, another song or another player pauses following
  ("Paused · Resume" in the menu-bar panel) and nothing is resumed without a
  click; a player opened after joining waits for Play; a friend's song is
  never started while they are paused. A song that can't be played offers
  its song.link page instead, and a full room says so.
- Discord: while sharing, the profile shows a Listen along button (the web
  page) beside Get Lunalyr. "Show a Join button on Discord" swaps the buttons
  for a Join party instead, since Discord refuses both at once.
- A new wallpaper type, Music video: the playing song's music video behind the lyrics, muted, filled to the screen and kept in time with the song (play, pause and seeks are followed; drift is corrected past about a third of a second). A video in your Music library is used first. With "Search YouTube for videos" on (off by default; sends the title and artist to YouTube), the official video is found on YouTube's search page and played in YouTube's privacy-enhanced player; each song's answer is remembered. A YouTube link can be pasted for any song. Songs without a video show the type chosen before Music video (or one picked in Settings), with a short note in Settings only. Per-song video timing for intros, plus Video dimming and Video blur. "Heavy scenes on main display only" keeps the video to the main display, and the video pauses whenever the wallpaper is covered or paused.
- Music video timing: a video 2 to 40 seconds longer than the song is taken to have that much intro, shown as "Estimated". A nudge, tap or drag of yours always wins ("Offset set by you"), and Reset goes back to the estimate.
- Tap to sync, for YouTube and library videos: in Settings › Music video, and in the menu-bar panel while a music video shows. Click it, then press any key (or click Tap now) the moment the singing starts in the video; armed later in the song, tap when the next line is sung in the video. The offset is the video's position at the tap, less 0.2 s for reaction time, minus that lyric line's time in the song, and becomes your own ("Offset set by you"), so it beats the estimate. Tap again to refine: the taps are averaged. Settings says the result, such as "Video starts 8.4 s ahead". Esc cancels. Only plain keys count, and only while Lunalyr's own window or panel is in front (no new permission is needed): not while typing in a text field, and not Command, Control or Option shortcuts or modifier keys alone.
- Music video: "Video earlier" and "Video later" in the menu-bar panel, next to Tap to sync, move the video a quarter second at a time, remembered for that video.

### Changed

- Lyrics timed only by the line or by long phrases, but labelled as word timing (some LRCLIB uploads), now count as line timing, so real word-by-word lyrics from another source (Kugou, for "Lemon" or "晴天") win.
- Apple Music's lyrics found through Lyrics+ rank as Apple Music's: after Music's own lyrics on this Mac, ahead of LRCLIB and the other sources. The source list says "Apple Music's lyrics" beside them.
- When LRCLIB's word timing is already showing and two other sources that answer later agree on different timing, the lyrics now switch to the better match at the next line break.
- The desktop player has a new look, "Sleeve": one card washed in the playing album's own colours (darkened for pale covers so the text stays readable), with a big cover and its record peeking out (it slides back in when you pause), the song in big type, the seek bar, and a round play button. Search and the queue now open in the card beside the cover; the player switch sits by the search, and the queue is a list of what played, what's playing and what's next. The card sits in the middle of the screen and stays centred when search or the queue opens, with the song and the play controls centred under the cover. Everything the player did before still works.
- The desktop player only comes up when the pointer slows down or rests in the middle of the desktop, not when it passes through; it stays up while you use it, and goes at once when the pointer moves onto a window. It arrives with a soft spring and leaves with a quicker fade.
- Desktop player buttons are bigger, light up as you press them, and play/pause, next (with shuffle off in Music) and seeks show their result at once. The "shuffle is on" note shows once after shuffle or the playlist changes, not every time. Flicked covers settle on a cover; a paused song's cover sits back a little.
- The desktop player follows Reduce Motion (no bending, depth or sliding: plain fades), Reduce Transparency (solid backgrounds) and Increase Contrast.
- A song change now crossfades the background once, after the new song's cover colours and lyrics are in (at most 2.5 s), instead of two or three times; a lyric upgrade later in the song no longer switches the background.
- Background crossfades no longer dim the screen halfway, and a second change arriving mid-fade carries on smoothly instead of cutting.
- The wallpaper fades in at launch or on a new display instead of popping in over black; visualisers, web scenes and imported pictures now fade in once they have a first frame, not into black first.
- Music video: a song change shows the cover's colours while the next video is found, instead of flashing the fallback wallpaper (it falls back after 3 s).
- Moving a web visualiser between the live scene and its stand-in (main display changed) now crossfades. Under Reduce Motion, a new album's still cover crossfades in.
- The text backing no longer steps darker when lyrics arrive, and the album tint fades with the colours.
- Song changes while the wallpaper is paused show the new background and colours together, without a jump on resume.
- The menu-bar line keeps one width per song, so the status items to its left no longer shift with every line; a line too wide is shown in two halves. It wakes the Mac about once a line instead of four times a second, dims while the music is paused, and waits 2 seconds before leaving between songs.
- The menu-bar panel no longer jumps in height when a song starts or stops. Covers, titles, play/pause, quick toggles, the timing value and status banners now change with short fades instead of cutting; play/pause answers the click at once, and the audio banner stays in place through Reconnect and says when it worked.
- The "Copy a lyric card" shortcut is now called "Open lyric card", which is what it does.
- Music video: pausing the song now leaves the video paused on its current frame instead of switching to the album-colour gradient. A YouTube video is shown as a picture of its last frame (YouTube's own pause button never shows), per display, and plays again from there on resume. After about ten minutes paused, the YouTube player is closed to save power and reopened on resume, with the frame kept on screen meanwhile. Covering or pausing the wallpaper, Reduce Motion, buffering, and times before or after the video still show the gradient.
- Smoother music video sync. A library video eases small drift away by playing up to 3% faster or slower instead of jumping, and seeks only past 1.5 s. A YouTube video seeks only for drift over a second that lasts, or a jump, and each seek is led by how long that player takes to land one, measured as it plays.
- The Player picker lists only installed players. Automatic follows browsers only with web players turned on, and VLC, Swinsian and VOX only with local players turned on. Onboarding names only the players installed on this Mac.
- Clicking a song in the desktop player builds the "Lunalyr Queue" in short steps: from the library 25 songs at a time, from a playlist about 20, so lyrics and progress keep updating while it is built.
- Fable is rewritten. Each line is set in one of five shapes (staircase, arch, zigzag, wave or ramp) and marks the word being sung with one of five accents (underline, ring, tile, star or corner brackets). The next line always has a different shape and accent, and a line looks the same each time it is drawn. Words land where they will stay and then hold still. Its place in the picker, word entrances, Editorial typography and Cutout · Highlight are unchanged.
- Lyric card MP4s with a video background over 2 seconds now last as long as the video (Clip length › Match background, the default). The lines play on their own timing inside it: if they finish early the last line stays up, fading out over the last half second when more than 3 seconds remain; if they run past the end they are cut there and the card window says how many lines won't fit. Match lyrics keeps the old length, looping the video with a 0.3 s crossfade at each seam (its sound loops with it) or cutting it. Pictures, GIFs and clips of 2 seconds or less always match the lyrics. A new Max 60 s option (off by default) caps any MP4. Every MP4's sound now fades out over its last 0.3 s, and the song fades over 0.4 s where it is cut or stops early. GIF and PNG exports are unchanged.
- The song in a lyric card MP4 is no longer dropped when its recording doesn't cover every selected line: the missing parts are silent and the export still says to record it again.
- Uses less battery while idle: a song paused for over a minute is checked every 10 seconds instead of every 2 (play, pause and track changes still show at once), and the hover check slows down while the pointer rests.
- Uses less memory over a long day: cover art kept for replays is capped, and large library covers are decoded once, at the size shown, away from the wallpaper's drawing.
- Uses less battery while the displays sleep or the screen is locked: the music player is re-checked every 10 seconds instead of every 2, and at once when the screens wake.
- Smoother stage layouts (Hinge, Broadside, Portal, Mosaic, Torque, Fable). Words spring in from rest, the strip and stacks glide on from word to word without a jolt, the word being sung hands its look to the next one over a moment instead of in one frame, and stacks no longer jump as a word is added. Lines leave at the same speed as in every other layout.
- With Reduce Motion, the stage layouts dissolve between steps instead of moving words around, and Hinge now fades out at the end of a line.
- Word entrances (Float up, Pop, Orbit, Glide, Unfold and the Cutouts) move the same in Torque and Fable as in every other layout.
- Settings controls move: switches slide, sliders glide on arrow keys and Reset (and keep your grip when dragged), segmented choices and the Calm/Bold ring animate, and pressed and keyboard-focus states show.
- Settings options that appear under a switch or choice now fade and slide in, and the sections below move smoothly instead of jumping.
- Settings pages reopen where you left them, and a page opened from elsewhere at a section no longer jumps back there on later visits.
- Hiding the Settings preview slides it away instead of rearranging the window mid-animation.
- Settings sidebar: arrow keys move between pages, ⌘F goes to search, and the selected page stays in view.
- Reset Adjustments, Forget and Forget All (remembered styles), Restore Recommended Order and Allow (excluded albums) can be undone with Edit › Undo. Forget All asks first.
- Clearer feedback in Settings: importing a wallpaper from the tiles shows progress, Google Fonts downloads show a spinner and a warning when they fail, failed lyric and reading imports look like warnings, and a failed translation offers Try Again.
- Timing & sources has Tap to Sync Lyrics… and its Undo, and the song offset slider stretches to ±30 s when an offset needs it.
- The welcome's sample lyric plays twice and then rests, and the word being sung is the brightest. Onboarding's buttons and the Pick a look status fade instead of popping, and VoiceOver moves to each step's title once it has settled.
- The colour preview in Lyric style redraws less often, and not at all under Reduce Motion or while Settings is in the background.
- Discord & lyric card shows whether Discord is connected ("Waiting for Discord" or "Connected as …") and whether listen-along sharing is waiting for music, can't reach the relay, or live with its listeners.
- Lyric style marks the word entrances a layout doesn't use on word-timed lyrics ("whole lines only"), with a note saying why; such an entrance no longer locks Reveal sung words.
- The shortcuts note in Menu bar & shortcuts now says what Open lyric card does, and searching Settings for "lyric card" finds that page too.

### Removed

- Music video: Lunalyr no longer sets a video's timing by itself (from YouTube captions, the library video's soundtrack, or its cuts against the beat), and never turns System audio's capture on for it. Timings it found before are no longer used: the video goes back to the length estimate until you tap, nudge or align it. Re-sync is gone; Align video's Automatic button is now Reset.

### Fixed
- Apple Music's lyrics from the Lyrics+ mirror that labels them "qApple" now rank as Apple Music's, as they do from the other mirrors, instead of as an ordinary source. Saved automatic choices are looked up again once.
- Readings below Japanese lyrics: a word with a doubled consonant that the reading spells across two characters (一回 ikkai, 学校 gakkou) is written as one word, not "ik kai", under floating and desktop lyrics and in Hinge and the other stage layouts.
- Readings below Japanese lyrics: where a word ends inside a timed part that goes on into the next word (Apple Music times 始まりに as 始 | まりに), each part now reads its own characters (haji under 始, mari ni under まりに) instead of the whole word's reading under the first part and only the rest after it.

- Portal, Torque, Hinge, Broadside, Mosaic and Fable: with readings "Below lyrics", each word's romanisation now arrives with that word. On an unspaced line (Japanese, Chinese) the whole line's reading used to sit under the first word from the moment the line began. And a word sung over several parts (笑っ てい た) now shares its reading out over them (wara · tte · ta) instead of putting it all under the first part, in every layout; where the parts are drawn as one word it still reads whole. The reading also fills in syllable by syllable with the word above it (思い出: omo, omoi, omoida), in every layout: the stage layouts, Scattered, Editorial, Constellation, Echo, Spoken, Cascade, Cutout and lyric cards. Fable no longer spaces a word's reading out by syllable ("omo i da").
- Desktop player: picking a song keeps the music going more often. A library song from search (or from the strip's history) that isn't in the playing playlist now carries on through the rest of its album. A playlist build that fails part-way still plays the song you picked and removes its half-made playlist, instead of leaving the old song playing; one song Music won't copy no longer stops the whole build; the library is copied 25 songs at a time, so a big copy is far less likely to run out of time; and only the last of several quick clicks plays.
- Desktop player: when a picked song can only play on its own (radio, a CD, a song not in your library, the last song of an album), a short note over the covers says so and why. Every step of picking a song in Music is written to the Mac's log (Console, subsystem local.verso.custom, category queue), with Music's error number when a step fails.
- Lyrics no longer shoot through lines. Some listener-made LRCLIB uploads cram a line's words into a split second (Wallows' "Hurts Me": eleven words in 0.04 s) or stamp a whole chorus within a few seconds (Clean Bandit's "Rather Be": 17 lines in 5 s). Timing like that now ranks below any source with sound timing, so LRCLIB's word timing loses its lead to Kugou's or NetEase's there; LRCLIB's other uploads for the song are searched too, and the source list says what is wrong ("a line crammed at 1:39"). It is still used when nothing else is timed. Songs cached before are looked up again.
- Music video: on a song change the old YouTube video now holds its last frame while it fades out, instead of dropping to the album-colour gradient. Pausing the wallpaper (or covering it) also keeps the frame.
- Music video: a YouTube video correcting its sync no longer blinks to the gradient; a short wait covers most seeks, and a longer one shows the frame from just before it. Videos now fade in and out with eased curves.
- Music video: a library video no longer goes through black before its first frame, and fades in smoothly.
- Music video with Reduce Motion: a YouTube video now shows its own still (faded in) instead of only the gradient.
- Desktop player: the time and lyric shown over the seek bar no longer sit on top of the song titles under the covers; the titles step aside while they show.
- Desktop player: with Reduce Motion, the wallpaper lyrics behind the player only fade, without blurring.
- Shortcut confirmations on the wallpaper stay sharp while the desktop player is up, and are no longer shown twice when the small confirmation under the menu bar already showed them.
- Romanisation set to "Below lyrics" now shows under the words in the Portal, Hinge, Broadside, Mosaic and Torque layouts too (only Fable showed it before). Each reading moves, scales and fades with its word, takes the highlight colour with the word being sung, and is counted when a layout shrinks to fit the screen.
- Imported wallpaper pictures are decoded off the main thread, so a large photo no longer stalls the wallpaper.
- Torque: long lines no longer sink and run off the bottom of the stage.
- Hinge: the last words of a line are no longer cut off half-way through folding away.
- Stage layouts: in Chinese, Japanese and Korean lines, each syllable fades in as it is sung instead of popping in. Mosaic no longer shows a word at two sizes at once as it shrinks into its stack.
- Tap to sync for lyrics: a tap pressed just after the timing is set no longer reaches the app you were in (Space there could pause the song); the keyboard comes back when the result closes, or at once with Esc or Return.
- Tap to sync for lyrics stops if a different lyric source replaces the lyrics mid-session, instead of saving timing for lyrics no longer shown.
- Tap to sync for lyrics: stopping on its own now says why (the song changed, it paused, or other lyrics loaded) instead of "Tap to sync stopped", and keeps your next tap from reaching the app behind. Past four taps it says how many more it will take.
- Tap to sync for lyrics: the panel fades in and out, each tap pops a dot and nudges the hand, the result shows a check mark or warning sign without the text jumping, and VoiceOver counts the taps. The result stays while the pointer is over it, and for 8 seconds when Undo is offered.
- A Shortcuts action that opens Lunalyr waits until Lunalyr has started before it runs.
- Lyrics from Kugou's word-timed files and from Kuwo no longer lose a line, or show a stray timestamp like "<01:60.00>", when a line or word starts within a few milliseconds of a whole minute.
- LRCLIB, QQ Music, Kugou and Kuwo no longer offer an edition of the song with the wrong length (which was then rejected) when one with the right length was also found.
- A song LRCLIB lists as instrumental no longer shows the lyrics of a sung edition with the same name and length.
- Accuracy first now picks the same lyrics whichever source answers first, so the choice (and the song's timing offset for it) no longer changes from one play to the next.
- LRC files that put a space between a line's timestamps ("[00:12.00] [00:45.00]Chorus") now show the line at every timestamp instead of the second one as text.
- After changing lyric sources, the lyrics on screen change once, between lines, to the best match, instead of possibly switching to a lesser one first.
- First launch: resting the pointer on the desktop while the welcome was open could make macOS ask whether Lunalyr may control Music before the welcome had explained why. The desktop player now appears on hover only once the welcome is finished.
- Launch at login: a warning from a failed attempt no longer stays on screen after one that worked. When Lunalyr is switched off in System Settings › Login Items, Settings now says so with an Open Login Items button instead of showing the switch as done, and the switch follows changes made in System Settings while Lunalyr is open.
- Imported wallpaper: importing another picture or video now deletes the copy Lunalyr kept of the previous one, instead of keeping every import in Application Support. If the kept copy goes missing, the wallpaper falls back to a generated one instead of black, and Settings says the file is missing and asks for it again.
- Lyrics from a broken source with an impossibly late line time no longer crash Lunalyr when that line or the break before it is shown.
- Song titles and credits: brackets such as "(Remix)" or "(feat. …)" now stay in the title shown as a song starts, instead of being drawn small and apart like a backing vocal.
- Hinge, Broadside, Portal, Mosaic and Torque: lyrics whose word times run out of order no longer crash Lunalyr; their words now appear in reading order.
- Echo: Lunalyr could crash as a song started when the layout (or the backing-vocal style) was Echo, while drawing the song's title in the background. Credits now also look the same on every launch.
- Desktop player: song and search text containing line breaks or other hidden control characters no longer breaks the Music script it is sent in.
- Desktop player: while you type a search with two displays, the player stays on the display you typed on instead of showing on both.
- Desktop player: a song that played in Spotify or a browser no longer shows in the Music strip's history, where clicking it could only fail.
- Desktop player: a "Lunalyr Queue" left behind when Music or Lunalyr quit part-way through starting a song is now removed the next time you pick a song, instead of staying as a second "Lunalyr Queue".
- Music video: after a song change, the old video now holds still while it fades out instead of jumping to the new song's position (which could flash its opening frame).
- Music video: a YouTube player kept hidden for about ten minutes (wallpaper covered, hidden or paused, Reduce Motion) is now closed so it uses nothing, and reopened when the video plays again. A hidden wallpaper whose video has not loaded no longer keeps checking it four times a second.
- Music video: Japanese and Korean video titles are now recognised, such as 「Title」 and 『Title』, 'Title' M/V, and the artist's name written in their own script next to the title.
- Music video: a library video of a song with the same name by another band (such as "The Who" and "The Kinks") is no longer picked just because the names share a word, and a YouTube channel only counts as the artist's when it is named after them, not when a short name like "IU" happens to be inside another channel's name.
- Music video: a YouTube video that loads but never starts playing (a sign-in or bot check, or a block YouTube reports no error for) now falls back to the normal wallpaper after 20 seconds, and is tried once more later, instead of leaving the colour gradient up for the whole song.
- Music video: when YouTube refuses to play a found video outside its site (age-restricted, not embeddable, removed), the song's next official video is tried, up to three, before the normal wallpaper is shown for it.
- Music video: the YouTube player is checked and muted again on every sync check, in case anything unmuted it.
- Music video: videos no longer run about 0.16 s ahead of the music. The video followed the lyrics' clock, which runs slightly early on purpose for the highlight.
- Music video: a YouTube video that ended up a fraction of a second to a second off now gets put back in step after a few seconds, instead of staying off for the rest of the song, and a small change of timing (a nudge, a tap) shows at once instead of only after the next big correction.
- Music video: the player's position is compared with the song's as of when it was read, not when the answer arrived, so YouTube videos no longer settle slightly ahead after each correction.
- Music video: your tap or nudge is now kept for the video you made it on. Another upload of the same song (a pasted link, the next official video) starts from its own timing instead of inheriting it.
- Music video: when searching YouTube, an official video as long as the song is preferred over a longer cut with scenes before or after the music, as it needs no guessing.
- Lyric cards: saving a second card into the same folder no longer fails to make the MP4; the new files are named "Lunalyr Lyric Card 2" and so on, and nothing is overwritten.
- Lyric cards: cancelling no longer leaves a half-made card (such as an MP4 without its sound) in the folder or the temporary folder.
- Lyric cards: recordings of the song are deleted when they are replaced, when the song changes and on the next launch, instead of piling up in the temporary folder.
- Lyric cards: a background video whose sound stops before its picture now repeats its sound in step with the picture, and a song that stops almost at once fades out instead of jumping quieter.
- Lyric cards: the progress bar no longer comes back after Cancel or after a card is made (which left Copy and Save greyed out).
- Lyric cards: the preview no longer flashes "Pick lines to preview" while you drag a slider or change an option.
- Lyric cards: opening the card window again (shortcut, menu, `lunalyr://card`) no longer throws away the lines you picked, the song recording or a card being made. A new song still starts afresh, and better lyrics arriving keep the lines you picked.
- Lyric cards: mixing an MP4's sound no longer freezes the card window, and Cancel now stops it. The status says what is happening ("Mixing the sound…", "Encoding the GIF…"), and the progress bar moves steadily through every format instead of jumping or stalling.
- Lyric cards: the bottom of the card window no longer jumps: progress (with a percentage and Cancel, which Esc also presses) and the result share one fixed line. A made card shows a check mark and Show in Finder, a failure says so with a warning sign, and any notes sit under Details. The result clears when you change an option.
- Lyric cards: while a card is made or the song is recorded, the lines and options are dimmed and locked (Cancel stays usable), so nothing changes underneath. Recording the song shows a spinner while it starts, then a bar and a countdown.
- Lyric cards: the preview cross-fades to each new version and dims with a spinner while it catches up; dropping a file on it shows a highlight; the Shape and Make tiles answer hover and clicks; option rows fade in and out instead of popping.
- Discord: the song now shows when Discord is opened after Lunalyr, or restarted, without waiting for the next song.
- Discord: updates stay within Discord's limit of five every 20 seconds, with room kept for a new song or a pause, so they are no longer dropped by Discord.
- Discord: long lines in scripts such as Thai, or with emoji, and a bad button link no longer make Discord reject the whole status.
- Discord: while paused or with nothing playing, Lunalyr checks for changes every 5 seconds instead of twice a second.
- Fable: a line ending in one very long word no longer shrinks when it fits.
- Fable: long lines no longer run off the stage or under the menu bar, and earlier words no longer fade away before the line has been read. Lines are wrapped, then shrunk only if they still do not fit.
- Fable: Arabic and other joined scripts are no longer split into reversed, unjoined letters, and right-to-left lines read from the right.
- Fable: with romanisation set to Below, each word's reading now shows under it. Fable used to drop readings that were split by word.
- Fable: Reduce Motion now stops the swoop-in, the letter spreading and the echo trails as well as the floating; words only fade in.
- Fable: words no longer drift on a loop the whole time a line is held, the colour and glow no longer snap off the previous word when the next one starts, and a chosen word entrance is now used.
- Lyric card MP4s: the Song level, Background video and sound file sliders now make an audible difference. Each sound is first brought to the same loudness (about -16 LUFS, measured on the part actually used), so a mastered song no longer drowns out a quieter video or phone recording at the same setting. The sliders work in decibels and show them: 100% is level with the others, 50% is -12 dB, 25% is -24 dB, 150% is +12 dB and 0 is off. The mix is rendered by Lunalyr itself, so levels above 100% are real gain, and a look-ahead limiter keeps peaks at -1 dBFS so nothing distorts. Measured on test tones, a song 20 dB louder than the video used to stay 14 dB above it at 50%; now it sits 12 dB below it. A new "Duck the song under the video's sound" option lowers the song by 12 dB while the background video's own sound plays.

- Listen along: when your copy of the song ends a moment before the host's, following no longer pauses as if you had skipped, and a song the host plays again on repeat is played again for you too.
- Listen along: quickly skipping through songs as host no longer leaves friends on the wrong song for up to ten seconds.
- Listen along: when the host plays from Apple Music, Spotify listeners are told the song can't be found on Spotify from here, instead of that it isn't on their Spotify.
- Web listen-along page: a paused song no longer shows the wrong time for late joiners. For songs the host plays from Apple Music, the page now offers Apple Music's own player (a preview) and plain Spotify, Apple Music, YouTube Music and song.link links; it no longer asks song.link's API, which has stopped working.
- Visualisers: a silent source with a tiny constant offset in its audio no longer shows a stuck bass glow and keeps the idle scene away.
- Visualisers with Reduce Motion or Dim Flashing Lights on: the first frames of a scene no longer show at full brightness before the brightness limiter is ready, and a display switching graphics chips no longer jumps to full brightness.
- Visualisers: switching from a heavy scene such as Spectrum Tunnel to a lighter one no longer leaves the new scene at reduced resolution.
- Lyrics: a word sung more than about nine seconds into a long line now appears, and a long held last word is no longer faded out while it is still being sung.
- Lyrics: lines that leave a moment after their last word now leave at the full frame rate instead of stepping.
- Lyrics: scrubbing or seeking within a song cross-fades smoothly instead of popping, and the line on screen no longer dims and blurs for a moment after a seek.
- Lyrics: a better lyric source arriving at the start of a song no longer makes the previous song's fading lyrics vanish; one that shows a different line cross-fades instead of cutting.
- Lyrics: the loading spinner and the "Nothing playing" notice fade out instead of disappearing in one frame.
- Hinge: a line's last words now finish folding away instead of being cut off part-way.
- Spoken, Cascade and Cutout with Reduce Motion: the column of words now dissolves to its next place at each word instead of jumping.
- Lyrics without word timing: the line being replaced no longer brightens for a moment as the next line appears, and the previewed first word of a line stays in place instead of blinking out and jumping when its line starts.
- Lyrics: a line now starts leaving a little earlier and lifts away as the next one arrives, so two lines no longer sit on top of each other in the middle of the screen at every change.
- Lyrics: words in very fast lines stay on screen for a moment instead of flashing, and after two very short lines the line before them finishes leaving instead of being cut off.
- Wallpaper while lyrics load: no more system spinner flashing on every song. A lookup that takes longer than a moment fades in the song's name instead, and looking the lyrics up again for a song already showing "no lyrics" no longer brings a spinner back mid-song.
- Wallpaper: when lyrics can't be found because the Mac is offline, it says so instead of "Lyrics unavailable".
- Wallpaper: the "can't read this player" notice names the same player as the menu bar and hover controls, and replaces "Nothing playing" with a cross-fade instead of the notice dropping and rising again.
- Lyrics: skipping a song during an instrumental intro or outro fades the interlude dots out instead of cutting them, they leave more gently, and credits on the old song no longer switch to the new song's title while they fade.
- Wallpaper: "Wallpaper paused" now shows when you pause the wallpaper with a shortcut, and pressing a shortcut again while its note is showing (cycling layouts, say) changes the words in place instead of blinking the note away and back.
- Lyrics: backing vocals keep to the other edge of the screen while a credit is showing, instead of landing on it.
- Lyrics without word timing: the last line of a song, or a line before a long break, now lights its words over the time it takes to sing them instead of spreading the highlight across the whole outro or break. Line start times are unchanged.
- Lyrics without word timing: ordinary lines no longer race through their words to the end long before the singing (test builds 61 to 65). In Portal, Hinge, Broadside, Mosaic, Torque and Fable those lines build word by word over the line again, instead of every word arriving within half a second of its start. Only the last line or a line before a long break is shortened, judged against the song's own pace, and not at all with "Treat long pauses as instrumental" off. Lyrics saved by those builds are corrected when shown.

## [1.0.0] - 2026-11-08

Build 21 for macOS 14 and later.

### Added

- Production credits ("Produced by:", "Lyrics by:", 作词 and the like) are shown in the background instead of being hidden or mistaken for lyrics, at full size and brightness along the top and bottom edges, for about four times longer than before. Credits are recognised in lyrics from every source, including Apple Music's TTML, and bracketed section labels like [Verse 1] are removed.
- Every song opens once with "Title - Artist", with the artist lit word by word using the Cutout · Highlight tile. Titles and artists repeated in the lyric file are not shown twice.
- Credits, the title and backing vocals each fade out their own way: credits lift off and soften, the title swells and dissolves, backing vocals sink.
- Six new lyric layouts: Hinge (text on two faces of a cube corner), Broadside, Portal (varied per line, with hand-drawn outlines), Mosaic, Torque, Fable (a different shape and accent every line). Torque follows whichever word entrance is chosen, and Editorial typography now applies to all of them.
- Layout pickers are grouped as Calm, Bold and Playful.
- Lyric cards can use a picture, GIF or video as the background, and an MP4 can carry sound: the background video's, any audio file, or the song itself, recorded as the selected lines play. Apple Music carries on from where the recording ended.
- A new Lunalyr mark: a crescent moon with a highlighted lyric line. It is the app icon, the menu-bar icon and the credit on lyric cards.
- Star Trails: each sung word lights a handful of vocal stars, the spot following the word's place in its line, and bass lights large stars low in the sky.
- Discord Rich Presence (off by default, in Settings > Share > Discord): the status shows the current lyric, or the song or artist, with the album cover, a progress bar, a "Get Lunalyr" button and "Paused" while paused. Lyrics can run ahead of the music (2.5 s by default) and breaks show "♪ Instrumental".
- Lyric cards: the MP4 can mix several sounds (the song, a background video's own sound and any number of audio files), each with its own level, and a Text size slider applies to every layout. The line picker follows the song when it changes.
- A faint shade under the menu bar, so a bright wallpaper does not whiten it (Wallpaper > Legibility, on by default).

### Changed

- Settings has a sidebar with search, grouped into Look, Words and App, and two looks, Calm and Bold, with live previews, shorter captions with an info button for the rest, and a new Music players page.
- Torque centres its stack by weight, so longer lines no longer sit low.
- The Lyric Card window scrolls its options, keeps Copy and Save in view, and returns to the front when copying or recording finishes.
- Stage layouts clear a line shortly after its last word instead of holding it until the next line starts.

### Fixed

- A line no longer flashes before or after the real line when a source supplies the same line with both line and word timing.

## [0.6.0] - 2026-11-07

Build 20 for macOS 14 and later.

### Added

- Lyric Card window: pick any lines from the playing song, choose a 4:5, 1:1, 9:16 or 16:9 card whose layout fits its shape, and make an MP4, GIF, PNG or any mix. MP4 is 30 frames a second H.264; PNG is a crisp still of up to three lines. Copy puts each format on the clipboard as an attachment, and Save… writes them to a folder.
- The AMLL TTML database as a lyric source: community word- and syllable-timed lyrics, found through NetEase's song id.
- Kugou lyrics now ask for word-timed KRC first and fall back to line timing.
- Soft and Clay looks for Settings, the menu-bar panel and the welcome, chosen on first launch or in Settings > App. Both keep full-contrast text and selection and drop their shadows under Increase Contrast.
- Match the music can change the lyric layout with every song. Choose which layouts take part and how many songs in a row each one gets.
- Backing vocals written in brackets, like (oh oh), animate word by word as small, soft lyrics behind the lead, in a layout you choose, and stay on screen a little longer.

### Changed

- Settings uses Look, Lyrics and App tabs with page chips instead of a sidebar, in a new violet accent with rounder cards. The menu-bar panel is grouped into cards, its Settings and Options buttons close it, and it is wider.
- Animated lyric GIFs export at the card's full size.
- Songs without a genre take their energy from the cover's colour and the lyrics' pace, so they no longer all land on the same look.
- Lyric recordings that closely match the playing song's length rank slightly higher among equal matches. Cached automatic lyric choices are looked up again.
- Lyric colours keep a tint on moderately bright wallpapers, and Constellation links each word to the previous one.

## [0.5.1] - 2026-11-06

Build 19 for macOS 14 and later.

### Changed

- Star Trails restores the original planes and their pink and lime trails. Kicks and distinct bass attacks pulse the glow along both trails. Beat Punch controls the strength, and the sky can still take its colours from the album cover.
- Album lyric colours favour hues present in the artwork, with contrasting highlights and a colour fallback for monochrome covers.
- The Mac and Windows apps share the rules that check lyric recording matches and remove duplicate cues in mixed-timing lyrics.

## [0.5.0] - 2026-11-06

Build 18 for macOS 14 and later.

### Added

- Copy animated lyric excerpts as GIFs. Choose the lyric layout and up to five lines on either side of the current line in Settings under **Menu bar & shortcuts → Share**. The card puts the cover, song title and artist credits below the lyrics.
- Add a menu-bar lyric ticker, configurable keyboard shortcuts, and per-song or per-artist style memory.
- Add Star Trails, Wavefield variants, Wavecore, Light 3D, Colour Strata and Overprint visualisers. Star Trails can blend its nebula from the album art.
- Add a lyric colour strength control, a white-to-colour sung sweep, custom highlight colours and a nine-stop animated album gradient.
- Add a **Use Default Folder** control for local Lyrimuse lyrics.

### Changed

- Redesign Settings, the menu-bar panel and first-run onboarding with clearer controls and live previews.
- Expand romanisation across scripts, refine album colour extraction and show instrumental cues over your own wallpaper.
- Reorganised the repository for contributors. The README is rewritten with screenshots, this changelog replaces `CHANGES.md`, and long-form documentation now lives in [`docs/`](docs/README.md), including a new [architecture overview](docs/ARCHITECTURE.md).
- Rewrote the contributing guide and pull request template, replaced the issue templates with issue forms, and added a code of conduct, a security policy, `.editorconfig` and `.gitattributes`.
- Moved the build and test entry points from the repository root into `Scripts/`. `Build.command` is now `Scripts/build.sh` and `Run-Tests.command` is now `Scripts/test.sh`. The performance helper is run directly as `Scripts/measure-performance.sh`.

### Removed

- The owner-only `Push-to-GitHub.command` upload helper. Use Git or GitHub Desktop.
- `DEVELOPMENT_BACKLOG.md`, internal notes from earlier AI-assisted development sessions.

### Fixed

- Preserve word timing within mixed-timing songs, suppress duplicate lyrics and prevent a full phrase from flashing during next-word previews or playback corrections.
- Keep Cutout Highlight active through the end of the line and improve GIF text fitting for long and short excerpts.

## [0.4.10] - 2026-11-04

Stable release, build 17. Copies that already include the updater can install it with **Check for Updates…**.

### Added

- **Fosfora Aurora** visualiser: seven luminous frequency ribbons, ported to native Metal from the MIT-licensed [Fosfora](https://github.com/kevinraymond/fosfora) shader at commit `2e85d3babca5b7f27426e211e58fe3c831fb667f`. Its licence is bundled and the original shader, descriptor and provenance are kept in `ThirdParty/Fosfora`. Global onset/beat flashes and shimmer are left out.

### Changed

- **Aurora Curtains** maps its full width to the 64-band logarithmic spectrum, with bass on the left and treble on the right. Each of its five lines favours a different register and phase, so local frequencies bend, widen and light their own part of the curtain instead of shifting the whole wallpaper.
- Silk Ribbons and Spectral Aurora have more local spectral curvature and a modest geometric response to transients. Spectrum Tunnel no longer hard-clamps its high-gain angular lanes and ridge geometry. Global flashes and camera jolts stay disabled.
- **Your wallpaper** now draws only the lyrics, in a transparent desktop window over your existing macOS wallpaper or third-party wallpaper app. No file selection, copy or screen capture is needed, the mode survives the low-power fallback, and the settings preview uses a neutral backdrop.
- The earlier file import is now labelled **Imported image or video**. Saved files and placement are kept.

### Fixed

- Interlude graphics no longer appear in the lyrics-only overlay.
- Live audio meters no longer rebuild the wallpaper and capture pickers while a menu is open.

_Validation: 90 native tests and 9 Python tests passed locally, including narrow FFT-peak spatial response and existing-wallpaper low-power coverage._

## [0.4.9] - 2026-11-04

Preview release, build 16.

### Changed

- Visualiser smoothing follows note attacks sooner and releases between phrases. The extra two-pole envelope's attack/release times drop from 180/600 ms to 55/220 ms; the FFT's existing filtering is unchanged, so attacks come through without jagged, waveform-driven geometry.
- Aurora Curtains has a stronger, spectrum-shaped sway and more thickness variation.

### Fixed

- The wallpaper keeps its size and position when lines are long or the lyric size changes. Lyrics are now placed over an independently sized wallpaper viewport.
- Aurora Curtains keeps its bass and mid variation at high sensitivity. A soft knee replaces the previous hard clamp.

_Validation: 89 native tests passed locally, including AppKit/SwiftUI viewport-layout and high-sensitivity Metal rendering regressions, plus 9 Python tests. Live system-audio capture was confirmed in the running Release build._

## [0.4.8] - 2026-11-04

Preview release, build 15.

### Added

- **Your wallpaper** (renamed **Imported image or video** in 0.4.10): import a local image or a silent looping video. Lunalyr validates the file and keeps its own copy, with Fill, Fit and top/bottom placement and orientation-aware video sizing. Low power mode still uses a lightweight wallpaper at 30 fps.
- **Aurora Curtains**, a dedicated audio visualiser built on the ambient GPU Aurora's material. Music shapes its layered curtains; the ambient original stays separate.
- Audio capture shows its startup stage, live meters and a packet counter, gives up after a startup deadline, and reports clearer tap and fallback errors.

### Changed

- Visualisers use the full sensitivity range (up to 3×) and respond to the Colour richness control.
- Silk Ribbons uses a smoother energy curve, and wallpaper controls that do not apply are hidden.

### Fixed

- The lyric size slider is applied after automatic fitting, so fitting can no longer cancel it. This covers word-timed, whole-line and plain-text lyrics.
- Editorial words keep their typeface as rolling lyric windows move.
- Changing an unrelated setting no longer restarts audio capture.
- A battery guard no longer stops capture while a visualiser is active.

_Validation: 87 native tests and 9 Python tests passed locally; the Release build was exercised with image import and rendering. Live capture was not verified for this build (macOS denied permission to the test copy). Synthetic GPU input is not evidence of live capture._

## [0.4.7] - 2026-11-04

Preview release, build 14.

### Added

- A native settings workspace with one live desktop preview and seven inspectors: Wallpaper, Typography, Lyrics, Readings, Album covers, Performance and About. The menu-bar panel is rebuilt to match.
- Lyric candidate cards with separate source, timing and reading labels; editable metadata search; LRC and TTML import; a clear way to reset a saved choice.
- **Kuwo** (line-synced) and **lyrics.ovh** (plain-text fallback) lyric sources. Existing installations can enable them in the Lyrics inspector's source list. Neither needs an account.
- **Restore recommended source order** in Lyrics.

### Changed

- **Accuracy first** is the default lyric selection for new installations. It rejects poor title, artist and duration matches, then prefers complete word timing, mixed timing, line timing and plain text, in that order. Source order breaks ties. This is a transparent heuristic, not a measured accuracy benchmark, and catalogue size is never used.
- The recommended source order is local exports, Lyrics+/KPoe, NetEase, LRCLIB, QQ, Kugou, Kuwo, then lyrics.ovh. Existing custom orders and enabled sources are kept.
- Valid word timing from any source is preferred over line-only results, even in Source order mode. Turn this preference off for strict source order.
- Song timing, source selection and readings are now separate. Pronunciation readings are labelled separately from translations, and line-only results are labelled **Line-synced**.
- Word coverage and timing are validated once when a result is applied, never in the frame loop. Punctuation variants are kept.
- Automatic lyric caches use a new policy fingerprint, so results chosen under the old policy are looked up again.

### Removed

- The previous settings panes, sample renderers and custom pane chrome.

### Fixed

- Line-only results no longer hide available word-timed matches from other sources.
- Results for a different recording of the same song are rejected.

_Validation: 83 native tests passed locally with no failures or skips, plus 9 Python helper tests. The Release build and new workspace were inspected on a Mac. Physical multi-monitor and controlled performance coverage remain outstanding._

## [0.4.6] - 2026-11-04

Preview release, build 13.

### Added

- Per-recording lyric offsets, stored separately from the global offset.
- A manual low power mode that also follows macOS Low Power Mode, stops unused capture and switches to lightweight wallpapers at 30 fps.
- Editorial typefaces on every composition.
- Real nested word timing from LRCLIB's Lyricsfile YAML, decoded with [Yams](https://github.com/jpsim/Yams) 6.2.2.

### Changed

- The app is rebranded as **Lunalyr**: name, app bundle, icon, menu and settings. The bundle identifier (`local.verso.custom`) and existing storage locations are unchanged.
- Settings use native, resizable navigation with a live desktop renderer preview instead of the fixed custom sidebar.
- When real word timing is missing, complete lines and readings are shown instead of invented word entrances.
- The LRCLIB word-timing preference is now opt-out. Explicit saved choices and strict priority are kept when it is turned off.
- Wider ribbon cores and continuous spectrum curvature; the original GPU Aurora curtains gain a smoothed musical sway.

### Removed

- The narrated walkthrough's narration source and speech resource.

### Fixed

- LRCLIB requests retry short 503/429 back-offs and fall back to search after an exact-match failure. Invalid word timing is treated as line-only.
- Lyric source settings now take effect outside the Sources pane.
- The low-power fallback is applied before animated artwork is chosen.

Apple Music lyric extraction was investigated and deferred; no Accessibility-based reading was added.

## [0.4.5] - 2026-11-04

Stable release, build 12. The first release published on the stable update feed.

### Added

- Native Metal **Spectral Aurora** and **Spectrum Tunnel** visualisers and an FFT analyser, adapted from the MIT-licensed [Synesthia](https://github.com/jonjaques/synesthia) at commit `05144bf0f03eea5cc4af8135e9d71553f1ac9202`. Its licence, attribution and an adaptation manifest are kept.
- **Silk Ribbons**, a quiet aurora variation and the default visualiser. Visualisers are complete wallpapers: audio shapes their own material and geometry.
- The stable update feed and public updater key are configured, so copies with the updater can use **Check for Updates**. Private signing material stays outside Git, and native test results are kept as CI artifacts. Preview publication is gated on native tests and a Release build; stable candidates stay as drafts until reviewed.

### Changed

- Audio now drives only the dedicated visualisers. Capture still uses the system tap with the compatibility fallback and bounded PCM health diagnostics.
- Supported PCM formats are decoded into independent left and right FFTs, so opposite-phase channels cannot cancel each other out. The spectrum is smoothed in time and frequency.
- Desktop defaults are calmer: slower motion, adaptive GPU resolution and a bounded number of frames in flight.
- Smaller words are larger and size contrast is lower across all eight compositions. Each complete line is fitted to the screen together with its reading, and rolling words are fitted to their measured, rotated glyph bounds.
- Constellation links light continuously, following the same vocal envelope as the words. Fixed graph slots and geometry caching are kept.
- Near-monochrome artwork gets a coordinated fan of hues, and the default gradient palette is broader. Ambient wallpaper motion no longer depends on live audio.

### Removed

- Audio-driven shader-domain deformation, colour-field distortion, lyric and background pulses, and the global beat-response controls.
- Kick-driven camera jumps and flashing stars.

### Fixed

- Text wrapping no longer reuses a stale width, and oversized words are reported instead of silently overflowing.
- `NSImage` is created on the main actor from validated image bytes, removing a Swift concurrency diagnostic.

_Validation: 70 native tests, including real Metal rendering, passed locally, as did 9 Python tests and four C suites built with sanitizers._

## 0.4.4 - 2026-11-04

Development build 11 and the first commit in this repository. Not published as a release.

### Fixed

- Release builds failed at `InstrumentalInterludeView.swift:40` because the compiler could not type-check a mixed numeric expression in reasonable time. Ribbon drawing and path construction now live outside the view builder, with explicitly typed `Double` and `CGFloat` calculations. The visual equations and settings are unchanged.

_Validation: the fix was made in source; a native rebuild had not yet been confirmed._

## 0.4.3

Development build; not published. Date not recorded.

### Added

- Automatic capture falls back to compatibility capture after a setup failure, missing or stalled callbacks, unsupported PCM, or eight seconds of silence while Music is playing. Explicit method choices are honoured, and compatibility capture never loops back into recovery. Output-device changes and display wake reconnect the session.
- Richer damped word entrances, held-note growth and drift, and line exits for the existing compositions. Word motion seeds are cached with the static typography, and Constellation keeps its fixed graph slots and envelopes.
- **Copy audio status**, plus an explanation when the response intensity is zero.

### Changed

- System-audio capture clocks its private aggregate device from the current output, waits for the device to be ready, disables physical input channels and analyses only the trailing tap channels, including interleaved layouts.
- Real audio-band energy is compressed so quieter playback still responds, with faster attacks, smooth releases and bounded intensity. Bass, mid and high deformation applies inside all 27 GPU materials, with stronger Tidal and Light Trails behaviour and responsive colour-field movement. (Replaced by the dedicated visualisers in 0.4.5.)
- In Automatic background mode, a generated GPU wallpaper is used while live audio is on, so animated album video cannot hide the response.
- Rolling typography uses a larger free stage with natural word bounds, onset-driven handoffs, distinct hero, column and collage paths, and fades before the stage edges. Long held words stay in focus; cadence, duration and real energy shape the motion, and seeking stays deterministic.
- The interlude spinner is replaced by flowing album-coloured ribbons, moving type and a next-vocal cue. Each composition's next-word preview switch is respected, and no countdown is shown when the return time is unknown.
- Pausing when the wallpaper is covered is now opt-in for new installations, because desktop occlusion can report a visible wallpaper as covered. Display-sleep pausing and existing explicit preferences are kept.
- The GitHub upload helper derives a missing repository-local Git author from the signed-in GitHub account, keeps existing identities and never force-pushes. The browser sign-in and workflow scope are documented.

### Fixed

- Compatibility capture consumes and discards its tiny 1 Hz screen stream so the stream starts reliably. No microphone output is requested and nothing is recorded.

_Validation: the 0.4.2 build passed all 53 Debug native tests on a Mac. This version adds five audio recovery and channel-selection tests (58 total), a portable motion regression suite and quiet, loud and noise audio checks. Native compilation and live checks were still pending._

## 0.4.2

Development build 9; not published. Date not recorded.

### Added

- [Sparkle](https://sparkle-project.org) 2.10.0 with **Check for Updates** in the menu and Behaviour settings. No feed is invented and no private key is bundled. Includes synchronised update configuration, signature-format and packaging checks, and signed-update preparation helpers.
- GitHub Actions workflows that test and build the Mac app and, on request, prepare a signed draft release. Normal build jobs are read-only; only the draft job can write releases. Signing material comes from Actions secrets and is removed from the runner afterwards.
- `Measure-Performance.command`, an owner-run helper that samples CPU locally and uploads nothing (now `Scripts/measure-performance.sh`).
- `Push-to-GitHub.command`, an owner-run upload command that never force-pushes.
- Bundled licence notices for upstream Verso and Sparkle.

### Changed

- Static scattered and rolling typography is cached, including font identity, glyph strings, held-word metadata and layout styling. The cache is invalidated by font loading, reading or source changes, and composition, spread and size changes.
- Unchanged words sit behind an `Equatable` glyph boundary; per-frame state (preview, karaoke, held-word lighting, seeking) still derives from playback time.
- Word measurements and flow rows use SwiftUI `Layout` caches.
- Line starts are prepared for binary search, and density is computed once per lyric result. Duplicate-timestamp and malformed-import behaviour is preserved.
- The lyric fallback is evaluated lazily, only when live audio is not running.

### Removed

- Hidden scrubber schedules and unnecessary battery lookups.

_Validation: 13 new native test methods (53 total) were added but not run in that environment; 9 Python helper tests passed. Native build, real performance and installed updates were not yet verified._

## 0.4.1

Development build 8; not published. Date not recorded.

### Added

- Frame-rate choices of 15, 30 or 60 fps in Behaviour, applied to the settings previews too. The default is 30 fps and the walkthrough is capped at 30 fps.
- Per-window occlusion and display-sleep handling: covered wallpapers pause their schedules and album videos independently, with a pause-when-covered preference.

### Changed

- The wallpaper no longer subscribes to the audio meter; it reads the latest response on its existing scheduled frame.
- The C connection graph is memoised per canvas, including empty graphs, and invalidated when geometry, viewport, count or clearance change. A caller asking for a prefix still gets the full cached graph, and the cache never publishes changes while drawing.
- Line-wide word filtering, cadence and density are computed once per lyric render.

### Fixed

- Settings and walkthrough hosting views are torn down after their windows close, including via the walkthrough's title-bar close button, without deleting a window that was reopened before cleanup ran.

_Validation: the C suite gained cache reuse, output equivalence, invalidation, independent-display, partial-output, empty-result and invalid-input checks; the 40 existing native tests were not run in that environment. This work responded to a reported 154.5% CPU reading; the reduction had not been measured on a Mac at the time._

## 0.4.0

Development build 7; not published. Date not recorded.

### Added

- **Spoken**, **Cascade** and **Cutout** compositions, built around individual word arrival, with stable word identities and timestamp-based scrolling across line changes and seeking.
- An optional faint next word (and its romanisation) for every composition, remembered per style, with a continuous handoff at the word's timestamp. Later words stay hidden.
- **Glide** and **Unfold** word entrances, smoother settling and Reduce Motion support.
- Album-coloured **Tidal** and **Light Trails** GPU effects, whose fluid fields and ribbons are shaped by the music, bringing the total to 27.
- System-audio analysis through private, unmuted Core Audio process taps on macOS 14.2 and later, with a selectable ScreenCaptureKit compatibility path and **Reconnect**. Floating-point and integer PCM are decoded instead of assuming Float32, unsupported formats are reported, and input health is judged from the actual samples.
- Interlude visuals during timed instrumental gaps, intros and outros: an album-coloured breathing ring with a next-vocal countdown when the return time is known, and a Behaviour toggle. Overlapping vocals are merged, short breaths ignored, unknown vocal boundaries in line-only lyrics left unknown, and explicit no-lyrics choices respected.

### Changed

- Constellation links stay anchored to fixed ink and entrance slots and are drawn behind the glyphs, with room reserved for the new entrances.
- An explicitly chosen GPU effect takes priority over animated album video; videos remain available in Automatic mode.
- Shared bloom and pulse are reduced, the flow clock is smoother, and analysis sensitivity is separate from visual intensity.

### Removed

- The global camera deformation.

_Validation: portable tests were extended for PCM formats, bounds, smoothing, the preview handoff curve, seeking and gap detection. Ten new XCTest methods (40 total) were added but not run in that environment, and no natively tested binary was produced for this version._

## 0.3.3

Development build 6; not published. Date not recorded.

### Fixed

- Controls panels no longer hide when the app deactivates: `NSPanel.hidesOnDeactivate` is off, app hiding cannot hide them, and they stay at their desktop level while the app is inactive. An unexpectedly hidden panel is shown again without activating the app.
- Hover detection asks AppKit which window is under the pointer and checks only that window's layer. This replaces an all-window scan that unrelated helper windows could confuse.
- Display-specific hover state, window positions, app-window blocking and same-display linger from 0.3.2 are kept.

### Added

- The build script reminds you to quit the old app before opening the new build.

_Validation: seven native metadata-classification tests were added, and the portable hit-classification suite was updated._

## 0.3.2

Development build 5; not published. Date not recorded.

### Fixed

- Hover state is tracked per display instead of with one global flag, and is read separately by the wallpaper and controls views.
- Each display gets its own controls panel; inactive panels let clicks through.
- Controls appear only over exposed desktop: normal app windows cancel the reveal. AppKit pointer coordinates are matched to Quartz window coordinates using the primary display's origin.
- Hover linger stays within one display, keeps the controls while you reach for a button, and clears when you switch screens or enter an app.
- Windows are initialised relative to their screen, then given explicit global frames. Wallpaper and control panels are rebuilt on display changes, and obsolete windows are closed.

### Added

- A portable desktop-interaction implementation with regression tests.

## 0.3.1

Development build 4; not published. Date not recorded.

### Fixed

- The Japanese tokenizer locale builds a `CFLocaleIdentifier` explicitly, fixing a compiler error.
- Asynchronous audio callbacks capture their controller weakly.
- Display-change notifications hop to the main actor, and the shared style picker is marked as main-actor UI.

Earlier history belongs to upstream Verso; see [docs/upstream](docs/upstream/README.md).

[Unreleased]: https://github.com/WaterBotol/Lunalyr/compare/v2.6.0...HEAD
[2.6.0]: https://github.com/WaterBotol/Lunalyr/compare/v2.5.0...v2.6.0
[2.5.0]: https://github.com/WaterBotol/Lunalyr/compare/v2.4.0...v2.5.0
[2.4.0]: https://github.com/WaterBotol/Lunalyr/compare/v2.3.0...v2.4.0
[2.3.0]: https://github.com/WaterBotol/Lunalyr/compare/v2.2.0...v2.3.0
[2.2.0]: https://github.com/WaterBotol/Lunalyr/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/WaterBotol/Lunalyr/releases/tag/v2.1.0
[2.0.2]: https://github.com/WaterBotol/Lunalyr/releases/tag/v2.0.2
[2.0.1]: https://github.com/WaterBotol/Lunalyr/releases/tag/v2.0.1
[2.0.0]: https://github.com/WaterBotol/Lunalyr/releases/tag/v2.0.0
[1.0.0]: https://github.com/WaterBotol/Lunalyr/releases/tag/v1.0.0
[0.6.0]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.6.0
[0.5.1]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.5.1
[0.5.0]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.5.0
[0.4.10]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.4.10
[0.4.9]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.4.9-preview
[0.4.8]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.4.8-preview
[0.4.7]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.4.7-preview
[0.4.6]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.4.6-preview
[0.4.5]: https://github.com/WaterBotol/Lunalyr/releases/tag/v0.4.5
