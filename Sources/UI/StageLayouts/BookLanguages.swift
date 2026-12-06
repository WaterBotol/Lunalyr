import Foundation
import NaturalLanguage

// MARK: - Book in the song's language
//
// A song is set into a book written in its own language: Japanese prose in
// a Mincho face for a Japanese song, Chinese in Songti for a Chinese one,
// Korean in Myungjo, and Spanish, French, German or Portuguese in the
// book face. The prose is written for Lunalyr, like the English, and not
// taken from any book. Japanese and Chinese are set without spaces, a
// character to a unit, with their punctuation kept off the start of a
// line (kinsoku) and a lyric quoted in their own quotation marks.

enum BookLanguage: String, Equatable, CaseIterable {
    case english, spanish, french, german, portuguese
    case japanese, simplifiedChinese, traditionalChinese, korean

    /// The language most of the song is sung in. A Japanese song with any
    /// kana is Japanese, however many of its words are in kanji.
    static func of(_ song: [LyricsFetcher.Line]) -> BookLanguage {
        let text = song.filter { !$0.isInstrumental }.map(\.text).joined(separator: "\n")
        guard !text.isEmpty else { return .english }
        let sample = String(text.prefix(2000))
        let kana = sample.unicodeScalars.filter { (0x3041...0x30FF).contains($0.value) }.count
        let han = sample.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        let hangul = sample.unicodeScalars.filter { (0xAC00...0xD7A3).contains($0.value) }.count
        let letters = max(1, sample.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count)
        // A song mostly in English with a line of another script stays English.
        if Double(kana + han + hangul) / Double(letters) > 0.25 {
            if kana >= 3 { return .japanese }
            if hangul > han { return .korean }
            if han > 0 {
                return NLLanguageRecognizer.dominantLanguage(for: sample) == .traditionalChinese
                    ? .traditionalChinese : .simplifiedChinese
            }
        }
        switch NLLanguageRecognizer.dominantLanguage(for: sample) {
        case .spanish?: return .spanish
        case .french?: return .french
        case .german?: return .german
        case .portuguese?: return .portuguese
        case .japanese?: return .japanese
        case .korean?: return .korean
        case .simplifiedChinese?: return .simplifiedChinese
        case .traditionalChinese?: return .traditionalChinese
        default: return .english
        }
    }

    /// Words are set apart by spaces (false: Japanese and Chinese).
    var spaced: Bool {
        switch self {
        case .japanese, .simplifiedChinese, .traditionalChinese: return false
        default: return true
        }
    }

    /// The book's face, and its italic (the same where it has none).
    var face: String {
        switch self {
        case .japanese: return "HiraMinProN-W3"
        case .simplifiedChinese: return "STSongti-SC-Regular"
        case .traditionalChinese: return "STSongti-TC-Regular"
        case .korean: return "AppleMyungjo"
        default: return BookMetrics().face
        }
    }

    var italic: String {
        switch self {
        case .japanese, .simplifiedChinese, .traditionalChinese, .korean: return face
        default: return BookMetrics().italic
        }
    }

    /// The prose between lyrics.
    var bridges: [String] {
        switch self {
        case .english: return BookProse.bridges
        case .traditionalChinese: return BookProseTranslations.traditional(BookProseTranslations.chineseBridges)
        default: return BookProseTranslations.bridges[self] ?? BookProse.bridges
        }
    }

    /// Openings that run into a lyric. In Japanese and Chinese they open
    /// the quotation the lyric is set in.
    var leads: [String] {
        switch self {
        case .english: return BookProse.leads
        case .traditionalChinese: return BookProseTranslations.traditional(BookProseTranslations.chineseLeads)
        default: return BookProseTranslations.leads[self] ?? BookProse.leads
        }
    }

    /// What follows a lyric: the quotation closed if a lead opened one,
    /// and a full stop unless the lyric ends its own sentence.
    func closing(after lyric: String, led: Bool) -> String? {
        switch self {
        case .japanese:
            if led { return "」" }
            guard let last = lyric.trimmingCharacters(in: .whitespaces).last else { return nil }
            return "。、！？…」』）!?.".contains(last) ? nil : "。"
        case .simplifiedChinese:
            if led { return "”" }
            guard let last = lyric.trimmingCharacters(in: .whitespaces).last else { return nil }
            return "。，！？…”）!?.".contains(last) ? nil : "。"
        case .traditionalChinese:
            if led { return "」" }
            guard let last = lyric.trimmingCharacters(in: .whitespaces).last else { return nil }
            return "。，！？…」）!?.".contains(last) ? nil : "。"
        default:
            return BookProse.closing(after: lyric)
        }
    }

    /// A lyric line needs a lead to read as part of a sentence: one that
    /// starts in lower case (no script without case ever does).
    func needsLead(_ lyric: String) -> Bool {
        spaced && (lyric.first.map { $0.isLowercase } ?? false)
    }

    /// Prose as units of type: words where words are spaced, otherwise a
    /// character each, with closing punctuation and small kana kept on the
    /// character before and opening brackets on the one after, so neither
    /// is left at a line's end or start. A run of Latin letters or digits
    /// stays one word.
    func units(_ text: some StringProtocol) -> [BookWall.Unit] {
        if spaced { return BookWall.words(text) }
        var pieces: [String] = []
        var latin = false
        var opening = ""
        for character in text {
            let isLatin = character.isASCII && (character.isLetter || character.isNumber)
            if character == " " { latin = false; continue }
            if Self.opening.contains(character) { opening.append(character); latin = false; continue }
            if !pieces.isEmpty, opening.isEmpty, Self.closingMarks.contains(character) || (isLatin && latin) {
                pieces[pieces.count - 1].append(character)
            } else {
                pieces.append(opening + String(character))
                opening = ""
            }
            latin = isLatin
        }
        if !opening.isEmpty { pieces.append(opening) }
        return pieces.map { BookWall.Unit(pieces: [BookWall.Piece(text: $0, lyric: nil)], spaced: false) }
    }

    /// Kept off the end of a line.
    static let opening: Set<Character> = ["「", "『", "（", "“", "‘", "〈", "《", "【", "("]
    /// Kept off the start of a line.
    static let closingMarks: Set<Character> = [
        "、", "。", "，", "．", "」", "』", "）", "”", "’", "〉", "》", "】", ")", "！", "？", "：", "；", "…", "‥",
        "ー", "ぁ", "ぃ", "ぅ", "ぇ", "ぉ", "っ", "ゃ", "ゅ", "ょ", "ゎ", "ァ", "ィ", "ゥ", "ェ", "ォ", "ッ", "ャ", "ュ",
        "ョ", "ヮ", "ヵ", "ヶ", "々", "・", ",", ".", "!", "?",
    ]
}

/// The prose in each language. Written for Lunalyr, in the plain, quiet
/// register of the English (`BookProse`).
enum BookProseTranslations {
    static let bridges: [BookLanguage: [String]] = [
        .japanese: [
            "やかんはとうに静かになっていた。",
            "角でバスがため息をつくように止まり、また走り去った。",
            "朝から誰も椅子を動かしていなかった。",
            "そのころには雨もほとんど上がっていた。",
            "橋のところまで歩いて、そこで立ち止まった。",
            "向かいの家に、ひとつだけ明かりがついていた。",
            "地図を古い折り目どおりにたたんだ。",
            "駅の時計はいつものように四分進んでいた。",
            "二階のどこかで、窓が枠の中でかたかたと鳴った。",
            "終わるのを忘れたような夕方だった。",
            "角のパン屋はもうシャッターを下ろしていた。",
            "水辺までの階段を数えて、もう一度数えなおした。",
            "猫は冷蔵庫の上から、そのすべてを見ていた。",
            "お茶が冷めるころには、通りから人がいなくなっていた。",
            "紙の舟がひとつ、側溝で動けずにいた。",
            "終電は遅れていたが、誰も気にしていなかった。",
            "洗い物は朝まで置いておくことにした。",
            "ラジオは局をつかまえては、また見失った。",
            "山ではもう雪が降りはじめていたが、町はまだだった。",
            "絵はがきは棚の上に、裏返しのまま置いてあった。",
            "窓を開けて、夏を部屋に入れた。",
            "港の向こうで、フェリーの汽笛が二度鳴った。",
            "ベンチの上に、誰かが開いたままの本を置いていった。",
            "街灯が、ためらうようにひとつずつ灯っていった。",
            "すぐには答えなかった。",
            "しばらく、どちらも何も言わなかった。",
            "角の喫茶店は暖かくて、オレンジの匂いがした。",
            "石段が冷たくなるまで、そこに座っていた。",
            "部屋のものは何もかも、元の場所にあった。",
            "庭の門が風で開いて、また閉じた。",
            "ずっとあとになって、それを書きとめた。",
            "遠くで犬が、何にともなく吠えていた。",
            "なぜかはわからないが、レシートは捨てずにおいた。",
            "潮が引いて、舟が傾いたまま残されていた。",
            "机のランプがかすかに鳴っていた。",
            "畑の脇を通って、遠回りして帰った。",
        ],
        .korean: [
            "주전자는 한참 전에 조용해져 있었다.",
            "모퉁이에서 버스가 한숨처럼 멈췄다가 다시 떠났다.",
            "아침부터 아무도 의자를 옮기지 않았다.",
            "그때쯤 비는 거의 그쳐 있었다.",
            "우리는 다리까지 걸어가서 거기 멈춰 섰다.",
            "길 건너 집에 불이 하나 켜져 있었다.",
            "나는 지도를 오래된 접힌 자국대로 접었다.",
            "역 시계는 늘 그렇듯 사 분 빨랐다.",
            "위층 어딘가에서 창문이 덜컹거렸다.",
            "끝나는 걸 잊어버린 것 같은 저녁이었다.",
            "모퉁이 빵집은 벌써 셔터를 내렸다.",
            "물가로 내려가는 계단을 세고, 다시 한 번 셌다.",
            "고양이는 냉장고 위에서 그 모든 걸 지켜보았다.",
            "차가 식을 무렵, 거리는 텅 비어 있었다.",
            "종이배 하나가 배수로에 걸려 꼼짝하지 않았다.",
            "막차는 늦었지만 아무도 개의치 않았다.",
            "설거지는 아침으로 미뤄 두었다.",
            "라디오는 방송을 잡았다가 다시 놓쳤다.",
            "산에는 벌써 눈이 내리기 시작했지만, 시내는 아직이었다.",
            "엽서는 여전히 선반 위에 뒤집힌 채 놓여 있었다.",
            "창문을 열어 여름을 들였다.",
            "항구 건너편에서 배의 기적이 두 번 울렸다.",
            "누군가 벤치 위에 책을 펼쳐 둔 채 두고 갔다.",
            "가로등이 망설이듯 하나씩 켜졌다.",
            "나는 바로 대답하지 않았다.",
            "한동안 우리 둘 다 아무 말도 하지 않았다.",
            "모퉁이 카페는 따뜻했고 오렌지 냄새가 났다.",
            "돌계단이 차가워질 때까지 거기 앉아 있었다.",
            "방 안의 모든 것이 원래 있던 자리에 그대로 있었다.",
            "정원 문이 바람에 열렸다가 다시 닫혔다.",
            "한참이 지나서야 나는 그것을 적어 두었다.",
            "멀리서 개 한 마리가 괜히 짖고 있었다.",
            "왜인지는 모르지만 영수증을 버리지 않았다.",
            "물이 빠지자 배들이 기운 채로 남아 있었다.",
        ],
        .spanish: [
            "La tetera llevaba un rato en silencio.",
            "Fuera, un autobús suspiró en la esquina y se marchó.",
            "Nadie había movido las sillas desde la mañana.",
            "Para entonces la lluvia era casi nada.",
            "Caminamos hasta el puente y nos quedamos allí.",
            "Había una luz encendida en la casa de enfrente.",
            "Doblé el mapa por sus pliegues de siempre.",
            "El reloj de la estación iba cuatro minutos adelantado, como siempre.",
            "En algún lugar del piso de arriba temblaba una ventana.",
            "Era una de esas tardes que se olvidan de acabar.",
            "La panadería de la esquina ya había bajado la persiana.",
            "Conté los escalones hasta el agua, y los volví a contar.",
            "El gato lo miraba todo desde lo alto de la nevera.",
            "Cuando el té se enfrió, la calle ya estaba vacía.",
            "Un barco de papel esperaba en la cuneta, sin ir a ninguna parte.",
            "El último tren llegó tarde, y a nadie le importó.",
            "Dejamos los platos para la mañana.",
            "La radio encontraba una emisora y la volvía a perder.",
            "Ya nevaba en los montes, aunque todavía no en el pueblo.",
            "La postal seguía en el estante, boca abajo.",
            "Abrí la ventana para que entrara el verano.",
            "La sirena del ferry sonó dos veces al otro lado del puerto.",
            "Alguien había dejado un libro abierto en el banco.",
            "Las farolas se encendieron una a una, como dudando.",
            "No contesté enseguida.",
            "Durante un rato ninguno de los dos dijo nada.",
            "El café de la esquina era cálido y olía a naranjas.",
            "Nos sentamos en los escalones hasta que la piedra se enfrió.",
            "Todo en la habitación estaba donde siempre había estado.",
            "La puerta del jardín se abrió con el viento y volvió a cerrarse.",
            "Mucho más tarde, lo escribí.",
            "A lo lejos, un perro ladraba a nada en particular.",
            "Guardé el recibo, aunque no sabría decir por qué.",
            "La marea había bajado y los barcos se quedaron inclinados.",
        ],
        .french: [
            "La bouilloire s'était tue depuis un moment.",
            "Dehors, un bus soupira au coin de la rue et repartit.",
            "Personne n'avait bougé les chaises depuis le matin.",
            "La pluie n'était presque plus rien, à ce moment-là.",
            "Nous avons marché jusqu'au pont, et nous nous sommes arrêtés là.",
            "Il y avait une lumière dans la maison d'en face.",
            "J'ai replié la carte le long de ses vieux plis.",
            "L'horloge de la gare avançait de quatre minutes, comme toujours.",
            "Quelque part à l'étage, une fenêtre tremblait dans son cadre.",
            "C'était un de ces soirs qui oublient de finir.",
            "La boulangerie du coin avait déjà baissé son rideau.",
            "J'ai compté les marches jusqu'à l'eau, puis je les ai recomptées.",
            "Le chat regardait tout cela du haut du frigo.",
            "Quand le thé fut froid, la rue s'était vidée.",
            "Un bateau en papier attendait dans le caniveau, sans aller nulle part.",
            "Le dernier train avait du retard, et personne ne s'en plaignait.",
            "Nous avons laissé la vaisselle pour le lendemain.",
            "La radio trouvait une station, puis la perdait.",
            "Il neigeait déjà sur les collines, mais pas encore en ville.",
            "La carte postale était toujours sur l'étagère, face contre le bois.",
            "J'ai ouvert la fenêtre pour laisser entrer l'été.",
            "La corne du ferry a sonné deux fois de l'autre côté du port.",
            "Quelqu'un avait laissé un livre ouvert sur le banc.",
            "Les réverbères s'allumèrent un à un, comme hésitants.",
            "Je n'ai pas répondu tout de suite.",
            "Pendant un moment, aucun de nous deux n'a rien dit.",
            "Le café du coin était chaud et sentait l'orange.",
            "Nous sommes restés sur les marches jusqu'à ce que la pierre refroidisse.",
            "Tout, dans la pièce, était exactement à sa place.",
            "Le portail du jardin s'ouvrit au vent et se referma.",
            "Plus tard, bien plus tard, je l'ai écrit.",
            "Au loin, un chien aboyait après rien de particulier.",
            "J'ai gardé le ticket, sans trop savoir pourquoi.",
            "La marée était descendue, laissant les bateaux penchés.",
        ],
        .german: [
            "Der Wasserkessel war schon eine Weile still.",
            "Draußen seufzte ein Bus an der Ecke und fuhr davon.",
            "Seit dem Morgen hatte niemand die Stühle verrückt.",
            "Der Regen war bis dahin fast verschwunden.",
            "Wir gingen bis zur Brücke und blieben dort stehen.",
            "Im Haus gegenüber brannte ein Licht.",
            "Ich faltete die Karte an ihren alten Knicken.",
            "Die Bahnhofsuhr ging vier Minuten vor, wie immer.",
            "Irgendwo oben klapperte ein Fenster in seinem Rahmen.",
            "Es war einer dieser Abende, die vergessen aufzuhören.",
            "Die Bäckerei an der Ecke hatte die Rollläden schon unten.",
            "Ich zählte die Stufen hinunter zum Wasser und zählte sie noch einmal.",
            "Die Katze sah sich das alles vom Kühlschrank aus an.",
            "Als der Tee kalt war, war die Straße leer.",
            "Ein Papierboot lag im Rinnstein und kam nicht vom Fleck.",
            "Der letzte Zug hatte Verspätung, und niemand störte sich daran.",
            "Das Geschirr ließen wir bis zum Morgen stehen.",
            "Das Radio fand einen Sender und verlor ihn wieder.",
            "Auf den Hügeln schneite es schon, in der Stadt noch nicht.",
            "Die Postkarte lag noch immer verkehrt herum auf dem Regal.",
            "Ich öffnete das Fenster und ließ den Sommer herein.",
            "Drüben am Hafen tutete die Fähre zweimal.",
            "Jemand hatte ein aufgeschlagenes Buch auf der Bank liegen lassen.",
            "Die Laternen gingen eine nach der anderen an, wie zögernd.",
            "Ich antwortete nicht gleich.",
            "Eine Weile sagte keiner von uns etwas.",
            "Das Café an der Ecke war warm und roch nach Orangen.",
            "Wir saßen auf den Stufen, bis der Stein kalt wurde.",
            "Alles im Zimmer war genau dort, wo es immer gewesen war.",
            "Das Gartentor ging im Wind auf und wieder zu.",
            "Später, viel später, schrieb ich es auf.",
            "In der Ferne bellte ein Hund, nach nichts Bestimmtem.",
            "Ich behielt den Kassenzettel, ohne zu wissen, warum.",
            "Die Ebbe hatte die Boote schräg im Schlick zurückgelassen.",
        ],
        .portuguese: [
            "A chaleira tinha ficado em silêncio havia algum tempo.",
            "Lá fora, um ônibus suspirou na esquina e foi embora.",
            "Ninguém tinha mexido nas cadeiras desde a manhã.",
            "A essa altura a chuva era quase nada.",
            "Caminhamos até a ponte e paramos ali.",
            "Havia uma luz acesa na casa do outro lado da rua.",
            "Dobrei o mapa pelas suas velhas dobras.",
            "O relógio da estação estava quatro minutos adiantado, como sempre.",
            "Em algum lugar no andar de cima, uma janela batia no caixilho.",
            "Era uma daquelas tardes que se esquecem de acabar.",
            "A padaria da esquina já tinha baixado as portas.",
            "Contei os degraus até a água, e contei de novo.",
            "O gato via tudo lá de cima da geladeira.",
            "Quando o chá esfriou, a rua já estava vazia.",
            "Um barquinho de papel parado na sarjeta, sem ir a lugar nenhum.",
            "O último trem atrasou, e ninguém se importou.",
            "Deixamos a louça para a manhã seguinte.",
            "O rádio achava uma estação e a perdia outra vez.",
            "Já nevava nas serras, mas ainda não na cidade.",
            "O cartão-postal continuava na estante, virado para baixo.",
            "Abri a janela para deixar o verão entrar.",
            "A buzina da balsa soou duas vezes do outro lado do porto.",
            "Alguém tinha deixado um livro aberto no banco.",
            "Os postes foram se acendendo um a um, como se hesitassem.",
            "Não respondi logo.",
            "Por um tempo, nenhum de nós disse nada.",
            "O café da esquina era quente e cheirava a laranja.",
            "Ficamos sentados nos degraus até a pedra esfriar.",
            "Tudo no quarto estava exatamente onde sempre esteve.",
            "O portão do jardim se abriu com o vento e fechou de novo.",
            "Muito mais tarde, eu escrevi.",
            "Ao longe, um cachorro latia para nada em especial.",
            "Guardei o recibo, embora não saiba dizer por quê.",
            "A maré tinha baixado e deixado os barcos inclinados.",
        ],
        .simplifiedChinese: chineseBridges,
    ]

    static let chineseBridges = [
        "水壶早就安静下来了。",
        "街角的公交车叹了口气，又开走了。",
        "从早上起，就没有人动过那些椅子。",
        "那时候，雨已经快停了。",
        "我们一直走到桥边，在那里停了下来。",
        "对面的房子里亮着一盏灯。",
        "我顺着旧折痕把地图叠好。",
        "车站的钟和往常一样，快了四分钟。",
        "楼上不知哪扇窗户在框里轻轻作响。",
        "那是一个忘了结束的傍晚。",
        "街角的面包店已经拉下了卷帘门。",
        "我数着通往水边的台阶，又重新数了一遍。",
        "猫在冰箱顶上看着这一切。",
        "等茶凉了，街上已经没有人了。",
        "一只纸船停在路边的水沟里，哪儿也去不了。",
        "末班车晚点了，可谁也不在意。",
        "碗留到第二天早上再洗。",
        "收音机找到一个电台，又把它弄丢了。",
        "山上已经开始下雪，城里还没有。",
        "那张明信片还扣在书架上。",
        "我打开窗，让夏天进来。",
        "渡轮的汽笛在港口那边响了两声。",
        "有人把一本书摊开放在长椅上。",
        "路灯一盏接一盏地亮起来，像是有些犹豫。",
        "我没有马上回答。",
        "有一阵子，我们谁都没有说话。",
        "街角的咖啡馆很暖和，有一股橙子的香味。",
        "我们在台阶上坐着，直到石头变凉。",
        "房间里的一切都还在原来的地方。",
        "院门被风吹开，又关上了。",
        "很久以后，我才把它写下来。",
        "远处有一只狗，不知在对什么叫。",
        "我留着那张收据，也说不清为什么。",
        "潮水退了，船都斜斜地留在滩上。",
    ]

    static let chineseLeads = [
        "回家的路上，我一直想着那一句“",
        "那时候我们常常对彼此说“",
        "收音机里那首老歌唱着“",
        "有人在书页的空白处写着“",
        "冰箱上的便条只写了一句“",
        "信封背面，我写下了“",
        "她总是轻轻地念着“",
        "走到楼梯口，我忽然想起那句“",
        "那条消息来的时候，只有一句“",
        "我在路灯下又说了一遍“",
    ]

    static let leads: [BookLanguage: [String]] = [
        .japanese: [
            "帰り道、何度もその言葉がよみがえった。「",
            "あの頃、私たちはよく言い合っていた。「",
            "顔も上げずに、私は言った。「",
            "ラジオの古い歌が、こう歌っていた。「",
            "本の余白に、誰かが書きこんでいた。「",
            "冷蔵庫のメモには、ひとことだけあった。「",
            "封筒の裏に、私はこう書いていた。「",
            "彼女はときどき、こうつぶやいた。「",
            "街灯の下で、もう一度言ってみた。「",
            "届いたメッセージには、それだけが書かれていた。「",
        ],
        .korean: [
            "집으로 걸어가는 내내 그 말이 떠올랐다 \u{2014}",
            "그때 우리는 서로에게 자주 말하곤 했다 \u{2014}",
            "라디오에서 오래된 노래가 흘러나왔다 \u{2014}",
            "누군가 책 여백에 적어 두었다 \u{2014}",
            "냉장고 메모에는 한 줄뿐이었다 \u{2014}",
            "가로등 아래서 나는 다시 말했다 \u{2014}",
        ],
        .spanish: [
            "De camino a casa no dejaba de volver,",
            "Recuerdo que pensé, en aquel momento,",
            "Solíamos decírnoslo el uno al otro,",
            "Y entonces, como si nada,",
            "Sin levantar la vista, dije",
            "La vieja canción de la radio decía",
            "Alguien había escrito en el margen",
            "La nota de la nevera solo decía",
            "En el reverso del sobre había escrito",
            "Lo dije en voz baja, casi para mí,",
        ],
        .french: [
            "Sur le chemin du retour, ça revenait sans cesse,",
            "Je me souviens d'avoir pensé, à ce moment-là,",
            "On se le disait souvent, l'un à l'autre,",
            "Et puis, comme si de rien n'était,",
            "Sans lever les yeux, j'ai dit",
            "La vieille chanson à la radio disait",
            "Quelqu'un avait écrit dans la marge",
            "Le mot sur le frigo disait seulement",
            "Au dos de l'enveloppe, j'avais écrit",
            "Je l'ai dit tout bas, surtout pour moi,",
        ],
        .german: [
            "Auf dem Heimweg kam es immer wieder,",
            "Ich weiß noch, wie ich damals dachte,",
            "Wir sagten es uns oft,",
            "Und dann, als wäre es nichts,",
            "Ohne aufzusehen, sagte ich",
            "Das alte Lied im Radio ging so,",
            "Jemand hatte an den Rand geschrieben",
            "Auf dem Zettel am Kühlschrank stand nur",
            "Auf die Rückseite des Umschlags hatte ich geschrieben",
            "Ich sagte es leise, fast nur zu mir,",
        ],
        .portuguese: [
            "No caminho de casa, voltava sem parar,",
            "Lembro de ter pensado, naquela hora,",
            "A gente dizia isso um para o outro,",
            "E então, como se não fosse nada,",
            "Sem levantar os olhos, eu disse",
            "A velha canção no rádio dizia",
            "Alguém tinha escrito na margem",
            "O bilhete na geladeira dizia só",
            "No verso do envelope, eu tinha escrito",
            "Eu disse baixinho, quase só para mim,",
        ],
        .simplifiedChinese: chineseLeads,
    ]

    /// Simplified Chinese prose in traditional characters, quoted in
    /// corner brackets as Taiwan and Hong Kong print it.
    static func traditional(_ lines: [String]) -> [String] {
        lines.map { line in
            let converted = line.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? line
            return converted.replacingOccurrences(of: "“", with: "「").replacingOccurrences(of: "”", with: "」")
        }
    }
}
