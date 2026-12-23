import Foundation

// MARK: - Action words in other languages
//
// "Action words" match the user's list first (English forms, and any word
// in another language they add), then built-in lists for the languages
// people most often sing in. A built-in list is only used where the line
// can be in that language: Korean on Hangul, Japanese on kana or kanji,
// Chinese on hanzi without kana, Vietnamese on its own letters; the
// Latin-script lists (Spanish, Portuguese, French, German, Italian,
// Indonesian, Tagalog) on any line, so they are kept to words and stems
// that are not English words. Missing a word is preferred over moving the
// wrong one.

enum ActionLexicon {
    /// What scripts a line is written in.
    struct Script: Equatable {
        var hangul = false, kana = false, han = false, vietnamese = false

        init() {}

        init(_ text: String) {
            for scalar in text.unicodeScalars {
                switch scalar.value {
                case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: hangul = true
                case 0x3040...0x30FF: kana = true
                case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF: han = true
                case 0x1EA0...0x1EF9, 0x01A0, 0x01A1, 0x01AF, 0x01B0, 0x0110, 0x0111, 0x0102, 0x0103: vietnamese = true
                default: break
                }
            }
        }

        var cjk: Bool { hangul || kana || han }
    }

    /// A word as the lists hold it: lowercased, accents and case folded
    /// (ß → ss), letters and digits only. CJK characters are kept as they are.
    static func fold(_ word: String) -> String {
        let folded = word.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
        var kept = ""
        for scalar in folded.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            kept.unicodeScalars.append(scalar)
        }
        return kept
    }

    /// The action `text` (a run as written) takes, and the list key it
    /// matched: the user's list first, then the built-in lists for the
    /// line's `script`.
    static func match(_ text: String, user: [String: WordAction],
                      script: Script) -> (key: String, action: WordAction)? {
        if let found = LyricWordIcons.match(text, in: user) { return (found.key, found.value) }
        let folded = fold(text)
        guard !folded.isEmpty else { return nil }
        if let action = user[folded] { return (folded, action) }
        guard let found = builtIn(text, folded: folded, user: user, script: script) else { return nil }
        // A candidate action (`WordAction.candidates`) moves only the user's own words.
        if WordAction.candidates.contains(found.action), !user.keys.contains(found.key) { return nil }
        return found
    }

    private static func builtIn(_ text: String, folded: String, user: [String: WordAction],
                                script: Script) -> (key: String, action: WordAction)? {
        if script.cjk {
            // The user's own CJK words: contained in the run, longest first.
            let own = user.keys.filter { Script($0).cjk }.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
            if let key = own.first(where: { folded.contains($0) }), let action = user[key] { return (key, action) }
            let lists: [Contained] = (script.hangul ? [korean] : [])
                + (script.kana || script.han ? [japanese] : []) + (script.han && !script.kana ? [chinese] : [])
            for list in lists {
                if let found = list.match(text) { return found }
            }
        }
        if script.vietnamese, let action = vietnamese[text.lowercased().trimmingCharacters(in: .punctuationCharacters)] {
            return ("vi:" + text.lowercased(), action)
        }
        // French and Italian elide an article onto the word (l'obscurité,
        // d'amore): the word after the apostrophe is tried too.
        var candidates = [folded]
        if let cut = text.lastIndex(where: { $0 == "'" || $0 == "\u{2019}" }) {
            let after = fold(String(text[text.index(after: cut)...]))
            if !after.isEmpty, after != folded { candidates.append(after) }
        }
        for candidate in candidates {
            for list in latin {
                if let found = list.match(candidate) { return found }
            }
        }
        return nil
    }

    // MARK: Latin-script lists

    /// Whole words (folded), and stems a word may run on from by at most
    /// four letters (folded, at least four letters long).
    struct Latin {
        let language: String
        let words: [String: WordAction]
        let stems: [(stem: String, action: WordAction)]
        let exclude: Set<String>

        func match(_ folded: String) -> (key: String, action: WordAction)? {
            guard !exclude.contains(folded) else { return nil }
            if let action = words[folded] { return ("\(language):\(folded)", action) }
            for entry in stems where folded.hasPrefix(entry.stem) && folded.count - entry.stem.count <= 4 {
                return ("\(language):\(entry.stem)", entry.action)
            }
            return nil
        }
    }

    static func words(_ action: WordAction, _ list: [String]) -> [(String, WordAction)] { list.map { ($0, action) } }

    static func latinList(_ language: String, words entries: [[(String, WordAction)]],
                          stems: [(String, WordAction)], exclude: [String] = []) -> Latin {
        var words: [String: WordAction] = [:]
        for group in entries { for (word, action) in group { words[word] = action } }
        return Latin(language: language, words: words, stems: stems.map { (stem: $0.0, action: $0.1) }, exclude: Set(exclude))
    }

    static let latin: [Latin] = [spanish, portuguese, french, german, italian, indonesian, tagalog]

    static let spanish: Latin = latinList("es", words: [
        words(.spin, ["gira", "giras", "giro", "girar", "girando", "giramos"]),
        words(.float, ["volar", "vuelo", "vuela", "vuelas", "volando", "flota", "flotar", "flotando"]),
        words(.dip, ["caer", "cae", "caes", "caigo", "cayo", "caida", "cayendo", "caemos", "caen"]),
        words(.hop, ["saltar", "salto", "salta", "saltas", "saltando", "brinca", "brincar", "brincando"]),
        words(.flicker, ["fuego", "arde", "ardo", "arder", "ardes", "ardiendo"]),
        words(.frost, ["hielo", "frio", "fria", "helado", "helada"]),
        words(.dark, ["sombra", "sombras", "tinieblas"]),
        words(.shatter, ["rompe", "romper", "rompes", "rompi", "rompio", "rompiendo", "rompo", "roto", "rota", "pedazos"]),
        words(.echo, ["eco", "ecos"]),
        words(.pulse, ["latido", "latidos", "latir"]),
        words(.wave, ["olas", "mar", "oceano", "marea"]),
        words(.sink, ["hundir", "hundo", "hunde", "hundiendo", "hundirme", "profundo", "profunda"]),
        words(.hop, ["bailar", "baila", "bailas", "bailo", "bailando", "bailamos", "baile", "perreo"]),
        words(.float, ["cielo", "alas"]),
        words(.dissolve, ["olvidar", "olvido", "olvida", "olvidame", "olvidarte"]),
        words(.frost, ["nieve"]),
        words(.moonlight, ["luna"]),
        words(.rush, ["corre", "correr", "corriendo", "prisa", "deprisa", "escapar", "huir", "veloz"]),
        words(.glitch, ["fallo", "falla", "averia", "estatica", "interferencia", "maquina"]),
        words(.sparkle, ["brillar", "brilla", "brillo", "brillante", "destello", "diamante", "diamantes", "dorado", "dorada", "resplandor"]),
        words(.free, ["libre", "libres", "libertad", "soltar"]),
        words(.stretch, ["estirar", "estira", "alcanzar", "distancia", "lejos", "lejano"]),
        // Added 23 Dec 2026.
        words(.rain, ["lluvia", "llueve", "llover", "lloviendo", "tormenta"]),
        words(.cry, ["llorar", "lloro", "llora", "lloras", "llorando", "lagrimas", "lagrima"]),
        words(.smoke, ["humo", "niebla", "cenizas"]),
        words(.wind, ["viento", "brisa"]),
        words(.mirror, ["espejo", "reflejo"]),
        words(.woozy, ["borracho", "borracha", "mareado", "mareada"]),
        words(.swing, ["columpio", "balanceo"]),
        words(.climb, ["escalera", "trepar"]),
        words(.slam, ["golpe", "golpes", "trueno"]),
        words(.write, ["escribir", "escribo", "escribi", "carta"]),
        words(.sleep, ["dormir", "duermo", "duerme", "durmiendo", "dormido", "dormida"]),
        words(.heavy, ["pesado", "pesada"]),
        words(.tick, ["reloj", "segundos"]),
        words(.closer, ["abrazo", "abrazame", "besos", "besame"]),
        // The ten added last.
        words(.breathe, ["respirar", "respira", "respiro", "respirando", "aliento"]),
        words(.cut, ["cortar", "corta", "cuchillo", "tijeras"]),
        words(.tear, ["rasgar", "rasga", "desgarra", "desgarrar"]),
        words(.stop, ["parar", "detente", "detener"]),
        words(.slow, ["lento", "lenta", "despacio", "despacito"]),
        words(.crazy, ["loco", "loca", "locos", "locura"]),
        words(.lost, ["perdido", "perdida", "perdidos"]),
        words(.alone, ["sola", "soledad", "solito", "solita"]),
        words(.follow, ["sigueme", "seguirte"]),
        words(.lock, ["candado", "cerrojo"]),
    ], stems: [
        ("tembl", .shake), ("tiembl", .shake), ("sacud", .shake),
        ("crece", .grow), ("crezc", .grow), ("creci", .grow),
        ("encog", .shrink), ("desapare", .dissolve), ("desvanec", .dissolve),
        ("quema", .flicker), ("quemo", .flicker), ("congel", .frost),
        ("sangr", .bleed), ("oscur", .dark), ("quebr", .shatter),
        ("derrit", .melt), ("derret", .melt), ("ahog", .sink),
    ], exclude: ["sangria", "sangrias"])

    static let portuguese: Latin = latinList("pt", words: [
        words(.float, ["voar", "voo", "voa", "voando", "voei"]),
        words(.dip, ["cair", "cai", "caio", "caiu", "caindo"]),
        words(.shake, ["tremer", "tremo", "treme", "tremendo"]),
        words(.hop, ["pular", "pulo", "pula", "pulando"]),
        words(.flicker, ["fogo", "fogueira"]),
        words(.frost, ["gelo", "gelado", "gelada"]),
        words(.bleed, ["sangue"]),
        words(.echo, ["eco"]),
        words(.wave, ["onda", "ondas", "mar", "oceano"]),
        words(.grow, ["crescer", "cresce", "cresceu", "cresco", "crescendo"]),
        words(.hop, ["dancar", "danca", "dancando", "danco", "rebola", "rebolar"]),
        words(.float, ["ceu", "asas"]),
        words(.dissolve, ["esquecer", "esqueci", "esquece", "sumir", "sumiu"]),
        words(.frost, ["neve"]),
        words(.moonlight, ["lua"]),
        words(.rush, ["correr", "corre", "correndo", "pressa", "depressa", "fugir"]),
        words(.glitch, ["falha", "falhou", "erro", "avaria", "defeito", "maquina"]),
        words(.sparkle, ["brilhar", "brilho", "brilha", "brilhante", "cintilar", "diamante", "dourado", "dourada"]),
        words(.free, ["liberdade", "soltar"]),
        words(.stretch, ["esticar", "alcancar", "distancia", "distante"]),
        // Added 23 Dec 2026.
        words(.rain, ["chuva", "chover", "chovendo", "tempestade"]),
        words(.cry, ["chorar", "choro", "chora", "chorei", "chorando", "lagrimas"]),
        words(.smoke, ["fumaca", "neblina", "cinzas"]),
        words(.wind, ["vento", "brisa"]),
        words(.mirror, ["espelho", "reflexo"]),
        words(.woozy, ["bebado", "bebada", "tonto", "tonta"]),
        words(.climb, ["escada", "escadas"]),
        words(.slam, ["trovao"]),
        words(.write, ["escrever", "escrevi", "escrevo"]),
        words(.sleep, ["dormir", "durmo", "dorme", "dormindo"]),
        words(.heavy, ["pesado", "pesada"]),
        words(.tick, ["relogio", "segundos"]),
        words(.closer, ["abraco", "abraca", "beijo", "beijos"]),
        // The ten added last.
        words(.breathe, ["respirar", "respira", "respiro", "respirando"]),
        words(.cut, ["cortar", "corta", "faca", "tesoura"]),
        words(.tear, ["rasgar", "rasga", "rasgado"]),
        words(.stop, ["parar", "parou"]),
        words(.slow, ["devagar", "lento", "lenta"]),
        words(.crazy, ["louco", "louca", "loucos", "loucura"]),
        words(.lost, ["perdido", "perdida", "perdidos"]),
        words(.alone, ["sozinho", "sozinha", "solidao"]),
        words(.follow, ["seguir"]),
        words(.lock, ["cadeado", "trancado", "trancada"]),
    ], stems: [
        ("flutu", .float), ("encolh", .shrink), ("desapare", .dissolve),
        ("queim", .flicker), ("congel", .frost), ("sangr", .bleed), ("escur", .dark),
        ("quebr", .shatter), ("derret", .melt), ("batiment", .pulse), ("afund", .sink), ("afog", .sink),
    ], exclude: ["tremendo", "sangria", "sangrias"])

    static let french: Latin = latinList("fr", words: [
        words(.spin, ["tourne", "tourner", "tournent", "tournoie", "tournoyer"]),
        words(.dip, ["tomber", "tombe", "tombes", "tombent", "tombee", "tombait", "tombant", "tombons", "tombez"]),
        words(.flicker, ["feu", "flamme", "flammes"]),
        words(.frost, ["glace", "froid", "froide", "gele", "geler", "gelee", "glacee"]),
        words(.bleed, ["saigne", "saigner", "saignant", "saignent"]),
        words(.dark, ["obscurite", "tenebres", "ombre", "ombres"]),
        words(.shatter, ["casse", "casser", "cassee", "eclats", "brisee", "briser"]),
        words(.melt, ["fondre", "fondu", "fondent"]),
        words(.grow, ["grandir", "grandis", "grandit", "grandissent", "grandissant"]),
        words(.hop, ["danse", "danser", "dansons", "dansent", "dansez"]),
        words(.float, ["ciel", "ailes"]),
        words(.dissolve, ["oublier", "oublie", "oublies", "oubliee"]),
        words(.frost, ["neige"]),
        words(.sink, ["profond", "profonde"]),
        words(.wave, ["mer", "houle"]),
        words(.sink, ["noie", "noyer", "noyee", "sombrer", "sombrent"]),
        words(.moonlight, ["lune"]),
        words(.rush, ["courir", "vite", "fuir", "vitesse"]),
        words(.glitch, ["panne", "erreur", "brouillage"]),
        words(.sparkle, ["briller", "brille", "brillant", "brillante", "scintille", "scintiller", "etincelle", "diamant", "diamants", "paillettes", "doree"]),
        words(.free, ["libre", "libres", "liberte", "delivre"]),
        words(.stretch, ["etirer", "atteindre", "lointain", "lointaine"]),
        // Added 23 Dec 2026.
        words(.rain, ["pluie", "pleut", "pleuvoir", "orage"]),
        words(.cry, ["pleurer", "pleure", "pleures", "pleurent", "larme", "larmes"]),
        words(.smoke, ["fumee", "brouillard", "brume", "cendres"]),
        words(.mirror, ["miroir", "reflet", "reflets"]),
        words(.woozy, ["ivre", "ivresse", "vertige", "vertiges"]),
        words(.climb, ["escalier", "escaliers", "grimper", "grimpe"]),
        words(.slam, ["tonnerre"]),
        words(.write, ["ecrire", "ecris", "ecrit"]),
        words(.sleep, ["dormir", "dors", "dort", "sommeil", "endormie", "endormi"]),
        words(.heavy, ["lourd", "lourde", "lourds"]),
        words(.tick, ["horloge", "secondes"]),
        words(.closer, ["embrasse", "embrasser", "enlace"]),
        // The ten added last.
        words(.breathe, ["respirer", "respire", "respires", "souffle"]),
        words(.cut, ["couper", "coupe", "couteau", "ciseaux"]),
        words(.tear, ["dechirer", "dechire", "dechiree"]),
        words(.stop, ["arreter", "arrete", "arretez"]),
        words(.slow, ["lentement", "lent", "lente"]),
        words(.crazy, ["fou", "folle", "folie"]),
        words(.lost, ["perdu", "perdue", "perdus"]),
        words(.alone, ["seul", "seule", "solitude"]),
        words(.follow, ["suivre"]),
        words(.lock, ["cadenas", "verrou"]),
    ], stems: [
        ("envol", .float), ("flott", .float), ("trembl", .shake), ("saut", .hop),
        ("retreci", .shrink), ("disparai", .dissolve), ("disparu", .dissolve),
        ("brul", .flicker), ("battement", .pulse),
    ], exclude: ["grandiose", "sauterelle"])

    static let german: Latin = latinList("de", words: [
        words(.dip, ["fallen", "fallt", "fiel", "fielen", "falle", "fallst"]),
        words(.flicker, ["feuer", "flamme", "flammen"]),
        words(.frost, ["eis", "kalt", "kalte", "friere", "frieren", "friert", "gefroren", "erfroren"]),
        words(.hop, ["springen", "springt", "sprang"]),
        words(.dark, ["schatten", "finster", "finsternis"]),
        words(.shatter, ["gebrochen", "zerbrochen"]),
        words(.echo, ["widerhall"]),
        words(.shake, ["beben", "bebt", "bebte", "bebten"]),
        words(.hop, ["tanzen", "tanz", "tanzt", "tanze", "tanzte"]),
        words(.float, ["himmel", "flugel", "luftballons", "luftballon"]),
        words(.dissolve, ["vergessen", "vergiss", "vergess", "vergesse"]),
        words(.frost, ["schnee"]),
        words(.sink, ["tief", "tiefer", "tiefe"]),
        words(.wave, ["welle", "wellen", "meer", "ozean"]),
        words(.sink, ["sinken", "sinkt", "versinken", "versinkt", "versank"]),
        words(.moonlight, ["mond", "mondlicht"]),
        words(.rush, ["rennen", "rennt", "renne", "schnell", "fliehen", "flieh", "flucht"]),
        words(.glitch, ["fehler", "storung", "rauschen", "absturz", "kaputt", "defekt", "maschine", "roboter"]),
        words(.sparkle, ["diamant", "diamanten"]),
        words(.free, ["freiheit", "befreit", "losgelassen"]),
        words(.stretch, ["dehnen", "strecken", "entfernung", "ferne", "endlos", "unendlich"]),
        // Added 23 Dec 2026.
        words(.rain, ["regen", "regnet", "regentropfen", "gewitter"]),
        words(.cry, ["weinen", "weine", "weint", "weinst", "tranen"]),
        words(.smoke, ["rauch", "nebel", "asche"]),
        words(.wind, ["sturm"]),
        words(.mirror, ["spiegel", "spiegelbild"]),
        words(.woozy, ["betrunken", "schwindlig"]),
        words(.swing, ["schaukel", "schaukeln"]),
        words(.climb, ["treppe", "klettern"]),
        words(.slam, ["donner"]),
        words(.write, ["schreiben", "schreibe", "schreibt", "geschrieben"]),
        words(.sleep, ["schlafen", "schlafe", "schlaf", "schlaft"]),
        words(.heavy, ["schwer", "schwere"]),
        words(.tick, ["sekunden"]),
        words(.closer, ["umarmen", "umarmung", "kuss", "kussen"]),
        // The ten added last.
        words(.breathe, ["atmen", "atme", "atmet", "atem"]),
        words(.cut, ["schneiden", "schnitt", "messer", "schere"]),
        words(.tear, ["zerrissen", "zerreissen"]),
        words(.stop, ["anhalten", "stopp"]),
        words(.slow, ["langsam", "langsamer"]),
        words(.crazy, ["verruckt", "wahnsinn"]),
        words(.lost, ["verloren", "verirrt"]),
        words(.alone, ["allein", "alleine", "einsam", "einsamkeit"]),
        words(.follow, ["folgen", "folge", "folgt"]),
        words(.lock, ["verriegelt", "eingesperrt"]),
    ], stems: [
        ("flieg", .float), ("schweb", .float), ("dreh", .spin), ("zitter", .shake),
        ("hupf", .hop), ("wachs", .grow), ("schrumpf", .shrink), ("verschw", .dissolve), ("verblass", .dissolve),
        ("brenn", .flicker), ("brannt", .flicker), ("blut", .bleed), ("dunkel", .dark), ("dunkl", .dark),
        ("zerbr", .shatter), ("schmelz", .melt), ("schmolz", .melt), ("schmilz", .melt), ("herzschlag", .pulse),
        ("ertrink", .sink), ("ertrank", .sink),
    ], exclude: ["gefallen", "drehbuch"])

    static let italian: Latin = latinList("it", words: [
        words(.spin, ["gira", "giro", "girare", "girando"]),
        words(.float, ["volare", "volo", "vola", "voli", "volando", "volato"]),
        words(.dip, ["cado", "cadi", "cade", "cadono", "caduto", "caduta", "cadendo", "cadere"]),
        words(.shake, ["tremo", "trema", "tremare", "tremando"]),
        words(.hop, ["salta", "salto", "saltare", "saltando"]),
        words(.flicker, ["fuoco", "fiamme", "fiamma"]),
        words(.frost, ["gelo", "ghiaccio", "freddo", "fredda", "gela"]),
        words(.bleed, ["sangue"]),
        words(.dark, ["buio", "ombra", "ombre"]),
        words(.shatter, ["rotto", "rotta", "frantumi"]),
        words(.echo, ["eco"]),
        words(.pulse, ["battito", "battiti"]),
        words(.wave, ["onda", "mare", "oceano"]),
        words(.grow, ["crescere", "cresce", "cresci", "cresco", "cresciuto"]),
        words(.hop, ["ballare", "balla", "ballo", "ballando", "balliamo"]),
        words(.float, ["cielo", "ali"]),
        words(.dissolve, ["dimenticare", "dimentico", "dimentica", "dimenticato"]),
        words(.frost, ["neve"]),
        words(.sink, ["profondo", "profonda"]),
        words(.moonlight, ["luna"]),
        words(.rush, ["correre", "corro", "fretta", "veloce", "fuggire", "scappa", "scappare"]),
        words(.glitch, ["guasto", "errore", "difetto", "interferenza", "statica", "macchina"]),
        words(.sparkle, ["brillare", "brilla", "brillante", "scintilla", "luccica", "diamante", "dorato", "dorata"]),
        words(.free, ["libero", "libera", "liberi", "liberta"]),
        words(.stretch, ["allungare", "raggiungere", "distanza", "lontano", "lontana"]),
        // Added 23 Dec 2026.
        words(.rain, ["pioggia", "piove", "temporale", "tempesta"]),
        words(.cry, ["piangere", "piango", "piange", "piangi", "lacrime", "lacrima"]),
        words(.smoke, ["fumo", "nebbia", "cenere"]),
        words(.wind, ["vento", "brezza"]),
        words(.mirror, ["specchio", "riflesso"]),
        words(.woozy, ["ubriaco", "ubriaca"]),
        words(.climb, ["scalare"]),
        words(.slam, ["tuono"]),
        words(.write, ["scrivere", "scrivo", "scritto"]),
        words(.sleep, ["dormire", "dormo", "dorme", "dormi"]),
        words(.heavy, ["pesante"]),
        words(.tick, ["orologio", "secondi"]),
        words(.closer, ["abbraccio", "abbracciami", "bacio", "baciami"]),
        // The ten added last.
        words(.breathe, ["respirare", "respiro", "respira"]),
        words(.cut, ["tagliare", "taglia", "coltello", "forbici"]),
        words(.tear, ["strappare", "strappa", "strappato"]),
        words(.stop, ["fermati", "fermare", "ferma"]),
        words(.slow, ["lento", "lenta", "lentamente"]),
        words(.crazy, ["pazzo", "pazza", "follia", "impazzire"]),
        words(.lost, ["perso", "persa", "smarrito"]),
        words(.alone, ["sola", "solitudine"]),
        words(.follow, ["seguimi", "seguire"]),
        words(.lock, ["lucchetto"]),
    ], stems: [ ("svani", .dissolve), ("scompar", .dissolve), ("bruci", .flicker), ("congel", .frost),
        ("oscur", .dark), ("spezz", .shatter), ("sciogl", .melt), ("sciolt", .melt),
        ("affond", .sink), ("annega", .sink),
    ])

    static let indonesian: Latin = latinList("id", words: [
        words(.spin, ["putar", "berputar", "memutar"]),
        words(.float, ["terbang", "melayang"]),
        words(.dip, ["jatuh", "terjatuh"]),
        words(.shake, ["gemetar", "bergetar"]),
        words(.hop, ["lompat", "melompat"]),
        words(.grow, ["tumbuh", "bertumbuh"]),
        words(.dissolve, ["hilang", "menghilang", "lenyap"]),
        words(.flicker, ["terbakar", "membakar", "bakar"]),
        words(.frost, ["beku", "membeku", "dingin", "salju"]),
        words(.bleed, ["darah", "berdarah"]),
        words(.dark, ["gelap", "kegelapan"]),
        words(.shatter, ["hancur", "patah", "retak"]),
        words(.melt, ["meleleh", "mencair"]),
        words(.echo, ["gema", "bergema"]),
        words(.pulse, ["detak", "berdetak"]),
        words(.wave, ["ombak", "lautan", "gelombang", "samudra"]),
        words(.sink, ["tenggelam"]),
        words(.rush, ["berlari", "lari", "cepat", "kabur", "mengejar", "kejar"]),
        words(.glitch, ["galat", "eror", "gangguan", "mesin"]),
        words(.sparkle, ["berkilau", "kilauan", "gemerlap", "berlian", "keemasan"]),
        words(.free, ["bebas", "kebebasan", "merdeka", "lepaskan"]),
        words(.stretch, ["jauh", "jarak", "meraih"]),
        // Added 23 Dec 2026.
        words(.rain, ["hujan", "badai"]),
        words(.cry, ["menangis", "tangis"]),
        words(.smoke, ["kabut"]),
        words(.wind, ["angin"]),
        words(.mirror, ["cermin", "bayangan"]),
        words(.woozy, ["mabuk", "pusing"]),
        words(.climb, ["mendaki", "tangga"]),
        words(.slam, ["petir", "guntur"]),
        words(.write, ["menulis", "tulis"]),
        words(.sleep, ["tidur", "tertidur"]),
        words(.tick, ["detik"]),
        words(.closer, ["peluk", "memeluk"]),
        // The ten added last.
        words(.breathe, ["bernapas", "napas", "nafas"]),
        words(.cut, ["potong", "pisau", "gunting"]),
        words(.tear, ["robek", "sobek"]),
        words(.stop, ["berhenti", "hentikan"]),
        words(.slow, ["perlahan", "lambat", "pelan"]),
        words(.crazy, ["gila"]),
        words(.lost, ["tersesat"]),
        words(.alone, ["sendiri", "sendirian", "kesepian", "sepi"]),
        words(.follow, ["ikuti", "mengikuti"]),
        words(.lock, ["kunci", "terkunci"]),
    ], stems: [])

    static let tagalog: Latin = latinList("tl", words: [
        words(.spin, ["ikot", "umiikot", "umikot"]),
        words(.float, ["lipad", "lumipad", "lumilipad"]),
        words(.dip, ["hulog", "nahulog", "mahulog", "bumagsak"]),
        words(.shake, ["nanginginig", "nanginig"]),
        words(.hop, ["tumalon", "tumatalon"]),
        words(.grow, ["lumaki", "lumalaki"]),
        words(.dissolve, ["nawala", "naglaho", "maglaho"]),
        words(.flicker, ["apoy", "nasusunog", "nagliliyab"]),
        words(.frost, ["yelo", "lamig", "malamig"]),
        words(.bleed, ["dugo", "duguan"]),
        words(.dark, ["dilim", "madilim", "kadiliman"]),
        words(.shatter, ["basag", "nabasag", "wasak", "durog"]),
        words(.melt, ["natunaw", "matunaw"]),
        words(.echo, ["alingawngaw"]),
        words(.pulse, ["tibok"]),
        words(.wave, ["alon", "dagat", "karagatan"]),
        words(.sink, ["nalunod", "lunod", "lumubog"]),
        words(.rush, ["tumakbo", "tatakbo", "takbo", "mabilis", "tumakas"]),
        words(.glitch, ["aberya", "depekto", "makina"]),
        words(.sparkle, ["kumikinang", "kinang", "kislap", "kumikislap", "diyamante", "ginintuan"]),
        words(.free, ["malaya", "kalayaan", "pakawalan"]),
        words(.stretch, ["malayo", "abutin"]),
        // Added 23 Dec 2026.
        words(.rain, ["ulan", "umuulan", "bagyo"]),
        words(.cry, ["umiiyak", "umiyak", "iyak", "luha"]),
        words(.smoke, ["usok", "ulap"]),
        words(.wind, ["hangin"]),
        words(.mirror, ["salamin"]),
        words(.woozy, ["lasing", "nahihilo"]),
        words(.slam, ["kulog", "kidlat"]),
        words(.write, ["sulat", "isulat"]),
        words(.sleep, ["tulog", "matulog", "natutulog"]),
        words(.heavy, ["mabigat"]),
        words(.tick, ["segundo", "orasan"]),
        words(.closer, ["yakap", "yakapin", "halik"]),
        // The ten added last.
        words(.breathe, ["huminga", "hininga"]),
        words(.cut, ["putol", "kutsilyo"]),
        words(.tear, ["punit", "napunit"]),
        words(.stop, ["tumigil", "huminto"]),
        words(.slow, ["mabagal", "marahan"]),
        words(.crazy, ["baliw", "nababaliw"]),
        words(.lost, ["naliligaw", "naligaw"]),
        words(.follow, ["sundan", "sumunod"]),
        words(.lock, ["kandado"]),
    ], stems: [])

    /// Vietnamese: whole syllables with their tone marks (the marks tell
    /// the words apart), only on a line with Vietnamese letters.
    static let vietnamese: [String: WordAction] = [
        "xoay": .spin, "bay": .float, "rơi": .dip, "run": .shake, "nhảy": .hop,
        "cháy": .flicker, "lửa": .flicker, "băng": .frost, "lạnh": .frost, "máu": .bleed,
        "mưa": .rain, "khóc": .cry, "khói": .smoke, "gió": .wind, "gương": .mirror, "ngủ": .sleep, "nặng": .heavy, "ôm": .closer,
        "thở": .breathe, "cắt": .cut, "xé": .tear, "dừng": .stop, "chậm": .slow, "điên": .crazy, "lạc": .lost, "khóa": .lock,
        "vỡ": .shatter, "sóng": .wave, "biển": .wave, "chìm": .sink,
    ]

    // MARK: CJK lists

    /// Words a run contains (longest first), and longer words that contain
    /// one but mean something else.
    struct Contained {
        let language: String
        let entries: [(word: String, action: WordAction)]
        let exclude: [String]

        init(_ language: String, _ groups: [[(String, WordAction)]], exclude: [String] = []) {
            self.language = language
            self.entries = groups.flatMap { $0 }.map { (word: $0.0, action: $0.1) }
                .sorted { $0.word.count != $1.word.count ? $0.word.count > $1.word.count : $0.word < $1.word }
            self.exclude = exclude
        }

        func match(_ text: String) -> (key: String, action: WordAction)? {
            var rest = text
            for word in exclude { rest = rest.replacingOccurrences(of: word, with: "\u{FFFC}") }
            for entry in entries where rest.contains(entry.word) {
                return ("\(language):\(entry.word)", entry.action)
            }
            return nil
        }
    }

    static let japanese = Contained("ja", [
        words(.spin, ["回る", "回って", "回り", "廻る", "くるくる", "回転"]),
        words(.float, ["飛ぶ", "飛ん", "飛べ", "飛び", "舞い", "浮か", "浮い"]),
        words(.dip, ["落ちる", "落ち", "堕ち"]),
        words(.shake, ["震え", "揺れ", "ふるえ"]),
        words(.hop, ["跳ね", "跳ん", "跳び", "跳ぶ", "ジャンプ"]),
        words(.grow, ["育っ", "育つ"]),
        words(.shrink, ["縮"]),
        words(.dissolve, ["消え", "薄れ"]),
        words(.flicker, ["燃え", "燃や", "炎", "焦が"]),
        words(.frost, ["凍え", "凍り", "凍る", "氷", "冷た"]),
        words(.bleed, ["血"]),
        words(.dark, ["闇", "暗"]),
        words(.shatter, ["壊れ", "砕け", "割れ", "崩れ"]),
        words(.melt, ["溶け", "溶か"]),
        words(.echo, ["響", "こだま", "木霊"]),
        words(.pulse, ["鼓動"]),
        words(.wave, ["波", "海"]),
        words(.sink, ["沈", "溺れ", "深い", "深く"]),
        words(.hop, ["踊", "ダンス"]),
        words(.float, ["翼"]),
        words(.frost, ["雪"]),
        words(.dissolve, ["忘れ"]),
        words(.moonlight, ["月光", "月明かり"]),
        words(.rush, ["走る", "走り", "走っ", "走れ", "駆け", "急げ", "逃げ", "追いかけ"]),
        words(.glitch, ["バグ", "ノイズ", "エラー", "故障", "誤作動", "砂嵐", "巻き戻"]),
        words(.sparkle, ["きらきら", "キラキラ", "輝", "きらめ", "煌め", "ダイヤモンド"]),
        words(.free, ["自由", "飛び立", "羽ばた", "解き放"]),
        words(.stretch, ["遠く", "遥か", "果てしな", "伸ばし", "伸ばす", "伸びる", "距離", "届く"]),
        // Added 23 Dec 2026.
        words(.rain, ["雨", "土砂降り"]),
        words(.cry, ["泣い", "泣き", "泣く", "涙"]),
        words(.smoke, ["煙", "霧"]),
        words(.wind, ["風", "嵐"]),
        words(.mirror, ["鏡", "水面"]),
        words(.woozy, ["酔っ", "酔い", "目眩", "めまい"]),
        words(.swing, ["ブランコ"]),
        words(.climb, ["階段", "登る", "登り", "登っ"]),
        words(.slam, ["叩き", "叩く", "叩い", "雷"]),
        words(.write, ["書いた", "書いて", "書く", "書き", "手紙"]),
        words(.sleep, ["眠る", "眠り", "眠れ", "眠っ", "眠い", "眠く", "おやすみ"]),
        words(.heavy, ["重い", "重く", "重さ"]),
        words(.flip, ["逆さ", "裏返"]),
        words(.tick, ["時計", "秒針", "カウントダウン"]),
        words(.closer, ["抱きしめ", "抱き寄せ", "キス", "くちづけ"]),
        // The ten added last.
        words(.breathe, ["息を", "呼吸", "吐息", "ため息"]),
        words(.cut, ["切り裂", "断ち切", "ナイフ", "ハサミ", "刃"]),
        words(.tear, ["引き裂", "破れ", "破り", "裂け"]),
        words(.stop, ["止まれ", "止まる", "止まっ", "止まら", "止めて", "立ち止ま"]),
        words(.slow, ["ゆっくり", "スロー"]),
        words(.crazy, ["狂っ", "狂い", "狂う", "狂お", "狂わ", "狂気", "クレイジー"]),
        words(.lost, ["迷子", "迷い", "迷っ", "迷路", "彷徨", "さまよ"]),
        words(.alone, ["ひとりぼっち", "一人ぼっち", "独り", "孤独"]),
        words(.follow, ["ついて来", "ついておいで", "後を追"]),
        words(.lock, ["鍵"]),
    ], exclude: ["影響", "暗記", "暗号", "落ち着", "回答", "今回", "一回", "毎回", "前回", "海外", "暗恋", "暗戀", "沈黙", "風邪", "風呂", "風景", "風船", "な風に", "いう風に", "禁煙", "音楽", "辞書", "秘書", "読書"])

    static let chinese = Contained("zh", [
        words(.spin, ["旋转", "旋轉", "转圈", "轉圈", "回旋"]),
        words(.float, ["飞", "飛", "飘", "飄", "漂浮"]),
        words(.dip, ["坠落", "墜落", "跌落", "掉落", "落下"]),
        words(.shake, ["颤抖", "顫抖", "发抖", "發抖", "摇晃", "搖晃"]),
        words(.hop, ["跳"]),
        words(.grow, ["成长", "成長", "长大", "長大"]),
        words(.shrink, ["缩小", "縮小"]),
        words(.dissolve, ["消失", "消散"]),
        words(.flicker, ["燃烧", "燃燒", "火焰", "燃"]),
        words(.frost, ["冰", "冻", "凍"]),
        words(.bleed, ["血"]),
        words(.dark, ["黑暗", "暗"]),
        words(.shatter, ["破碎", "碎", "崩溃", "崩潰"]),
        words(.melt, ["融化", "溶化"]),
        words(.echo, ["回声", "回聲", "回音"]),
        words(.pulse, ["心跳"]),
        words(.wave, ["海浪", "波浪", "浪花", "海"]),
        words(.sink, ["沉没", "沉沒", "下沉", "沉入", "淹没", "淹沒", "深海"]),
        words(.hop, ["跳舞", "舞"]),
        words(.float, ["翅膀", "天空"]),
        words(.frost, ["雪"]),
        words(.dissolve, ["忘记", "忘記"]),
        words(.flicker, ["火"]),
        words(.moonlight, ["月光", "月亮"]),
        words(.rush, ["奔跑", "快跑", "逃跑", "追逐", "飞奔", "飛奔", "狂奔"]),
        words(.glitch, ["故障", "乱码", "亂碼", "杂讯", "雜訊", "错误", "錯誤", "噪音", "倒带", "倒帶", "机器人", "機器人"]),
        words(.sparkle, ["闪耀", "閃耀", "闪闪", "閃閃", "闪亮", "閃亮", "闪烁", "閃爍", "钻石", "鑽石", "璀璨", "金色"]),
        words(.free, ["自由", "飞走", "飛走", "展翅", "释放", "釋放"]),
        words(.stretch, ["遥远", "遙遠", "远方", "遠方", "距离", "距離", "无尽", "無盡", "伸展", "延伸"]),
        // Added 23 Dec 2026.
        words(.rain, ["下雨", "雨"]),
        words(.cry, ["哭", "眼泪", "眼淚", "泪", "淚"]),
        words(.smoke, ["烟", "煙", "雾", "霧"]),
        words(.wind, ["微风", "微風", "风吹", "風吹"]),
        words(.mirror, ["镜子", "鏡子", "倒影"]),
        words(.woozy, ["喝醉", "醉"]),
        words(.climb, ["楼梯", "樓梯"]),
        words(.write, ["写下", "寫下"]),
        words(.sleep, ["睡着", "睡著", "入睡", "沉睡"]),
        words(.heavy, ["沉重"]),
        words(.flip, ["颠倒", "顛倒"]),
        words(.tick, ["时钟", "時鐘", "倒数", "倒數"]),
        words(.closer, ["拥抱", "擁抱", "亲吻", "親吻"]),
        // The ten added last.
        words(.breathe, ["呼吸"]),
        words(.cut, ["剪断", "剪斷", "刀"]),
        words(.tear, ["撕"]),
        words(.stop, ["停止", "停下", "停住"]),
        words(.slow, ["慢慢", "缓缓", "緩緩", "放慢"]),
        words(.crazy, ["疯", "瘋"]),
        words(.lost, ["迷路", "迷失", "迷茫"]),
        words(.alone, ["孤单", "孤單", "孤独", "孤獨", "寂寞"]),
        words(.follow, ["跟随", "跟隨", "追随", "追隨"]),
        words(.lock, ["锁", "鎖"]),
    ], exclude: ["暗恋", "暗戀", "飞机", "飛機", "海报", "海報", "火车", "火車", "雪碧"])

    static let korean = Contained("ko", [
        words(.spin, ["빙빙", "회전"]),
        words(.float, ["날아", "떠올라", "떠다니", "떠다녀"]),
        words(.dip, ["떨어지", "떨어져", "떨어졌"]),
        words(.shake, ["떨려", "떨리", "흔들"]),
        words(.hop, ["뛰어올", "점프"]),
        words(.grow, ["자라나", "자라고", "자랐"]),
        words(.shrink, ["작아져", "작아지"]),
        words(.dissolve, ["사라지", "사라져", "사라졌"]),
        words(.flicker, ["불타", "타오르", "타올라", "불꽃"]),
        words(.frost, ["얼어", "얼음", "차가운"]),
        words(.bleed, ["피가", "피를", "피눈물"]),
        words(.dark, ["어둠", "어두"]),
        words(.shatter, ["부서지", "부서져", "깨져", "깨지"]),
        words(.melt, ["녹아", "녹는"]),
        words(.echo, ["메아리"]),
        words(.pulse, ["두근", "심장 소리"]),
        words(.wave, ["파도", "바다"]),
        words(.sink, ["가라앉", "잠겨", "깊은", "깊이"]),
        words(.hop, ["춤", "댄스"]),
        words(.float, ["날개", "하늘"]),
        words(.dissolve, ["잊어", "잊혀", "잊지"]),
        words(.flicker, ["뜨거운"]),
        words(.moonlight, ["달빛"]),
        words(.rush, ["달려", "서둘러", "도망", "빨리", "쫓아"]),
        words(.glitch, ["오류", "에러", "버그", "노이즈", "잡음", "되감", "로봇"]),
        words(.sparkle, ["반짝", "빛나", "다이아몬드", "황금빛"]),
        words(.free, ["자유", "날아가", "풀려나"]),
        words(.stretch, ["멀리", "끝없이", "닿아", "늘어나"]),
        // Added 23 Dec 2026.
        words(.rain, ["빗속", "빗물", "빗소리"]),
        words(.cry, ["눈물", "울어", "울고", "울지"]),
        words(.smoke, ["연기", "안개"]),
        words(.wind, ["바람"]),
        words(.mirror, ["거울"]),
        words(.woozy, ["취해", "취한", "어지러"]),
        words(.swing, ["그네"]),
        words(.climb, ["계단"]),
        words(.slam, ["천둥"]),
        words(.write, ["편지"]),
        words(.sleep, ["잠들", "잠이", "졸려"]),
        words(.heavy, ["무거"]),
        words(.flip, ["거꾸로"]),
        words(.tick, ["시계"]),
        words(.closer, ["안아", "키스"]),
        // The ten added last.
        words(.breathe, ["숨을", "숨이", "숨쉬"]),
        words(.cut, ["잘라", "칼날", "가위"]),
        words(.tear, ["찢"]),
        words(.stop, ["멈춰", "멈추", "멈췄", "멈출"]),
        words(.slow, ["천천히", "느리게", "느린"]),
        words(.crazy, ["미쳐", "미친", "미치"]),
        words(.lost, ["헤매", "헤맨"]),
        words(.alone, ["혼자", "외로"]),
        words(.follow, ["따라와", "따라가"]),
        words(.lock, ["자물쇠", "잠긴"]),
    ], exclude: ["커피", "멈춤"])
}
