import Foundation

/// Words as they are sung, where the system tokenizer reads them another
/// way: it gives the formal reading (明日 asu, 身体 shintai), misses a
/// compound's voicing (笑い声 waraikoe, 誕生日 tanjouhi) or takes a word
/// apart (真っ新 ma arata). Checked against the romaji of 300 songs.
enum JapaneseLyricWords {
    /// A reading given to a stretch of a line, in UTF-16 units.
    struct Match: Equatable {
        var location: Int
        var length: Int
        var reading: String
        /// Written onto the word before it (動き|出そう ugokidasou).
        var joins = false
    }

    /// Each entry is a word and its reading. In brackets, only that part is
    /// read this way and the rest is what must stand round it (いつの[間]に).
    private static let entries = """
    明日 ashita|明後日 asatte|一昨日 ototoi|明日香 asuka|明々後日 shiasatte
    の[側] soba|[傍]に soba|[傍]で soba|の[傍] soba|傍ら katawara|目を[擦]る kosu|まぶた[擦]る kosu|憂い urei|御節介 osekkai|水面下 suimenka|[0]から zero|[1]から ichi|100個 hyakko|[0]に zero
    身体 karada|身体中 karadajuu|身体検査 shintaikensa|身体的 shintaiteki|身体能力 shintainouryoku|体中 karadajuu
    いつの[間]に ma|何時の[間]に ma|という[間] ma|束の[間] ma|つかの[間] ma|知らぬ[間] ma|見る[間] ma|瞬く[間] ma|積もる[間]に ma|間もな mamona|間に合 mania|間際 magiwa|狭間 hazama|合間 aima
    空の[下] shita|星の[下] shita|月の[下] shita|雲の[下] shita|雨の[下] shita|木の[下] shita|桜の[下] shita|傘の[下] shita|の[下]で shita|の[下]に shita|の[下]を shita|の[下]、 shita
    一人一人 hitori hitori|一人ぼっち hitoribocchi|独りぼっち hitoribocchi|一人きり hitorikiri|独り hitori|独り言 hitorigoto|君[一人] hitori
    一度 ichido|二度 nido|三度 sando|一回 ikkai|一つ hitotsu|二つ futatsu|三つ mittsu|五つ itsutsu|一歩 ippo|一歩一歩 ippo ippo|一言 hitokoto|一言一句 ichigon ikku|一本道 ipponmichi|一筋 hitosuji|一粒 hitotsubu|一雫 hitoshizuku|一片 hitohira|一欠片 hitokakera|一文字 hitomoji|一息 hitoiki|一際 hitokiwa|一目 hitome|一吹き hitofuki|二吹き futafuki|一匹 ippiki|一挙手一投足 ikkyoshu ittousoku|一日 ichinichi|一日中 ichinichijuu|一晩中 hitobanjuu|一番星 ichibanboshi|一握り hitonigiri|一欠けら hitokakera|一齧り hitokajiri|一輪 ichirin|一途 ichizu|一人占め hitorijime|独り占め hitorijime
    1番 ichiban|1つ hitotsu|2つ futatsu|3つ mittsu|1度 ichido|2度 nido|1回 ikkai|1歩 ippo
    四六時中 shirokujichuu|四月 shigatsu|七月 shichigatsu|九月 kugatsu|二十歳 hatachi|二十日 hatsuka|三日月 mikazuki|七夕 tanabata|月火水木金 getsukasuimokukin
    何億 nan'oku|何兆 nanchou|何光年 nankounen|何十 nanjuu|何百 nanbyaku|何千 nanzen|何章 nanshou|何処 doko|何故 naze|何時か itsuka|何時も itsumo|何時まで itsumade|何時だって itsudatte|何時でも itsudemo|何気な nanigena|何者 nanimono|何色 naniiro|何事 nanigoto|何か nanika|何も nanimo|何だか nandaka
    不器用 bukiyou|無器用 bukiyou|不格好 bukakkou|不恰好 bukakkou|不細工 busaiku|無愛想 buaisou|不愛想 buaisou|無様 buzama|無邪気 mujaki|無垢 muku
    真っ新 massara|真っ直ぐ massugu|真直ぐ massugu|真っ只中 mattadanaka|真っ逆さま massakasama|真ん中 mannaka|真ん丸 manmaru|真っ赤 makka|真っ青 massao|真っ白 masshiro|真っ黒 makkuro|真っ暗 makkura|真っ最中 massaichuu
    春風 harukaze|春吹雪 harufubuki|春色 haruiro|夏色 natsuiro|冬景色 fuyugeshiki|雪景色 yukigeshiki|夜景 yakei|花吹雪 hanafubuki|桜吹雪 sakurafubuki|紙吹雪 kamifubuki|秋風 akikaze|北風 kitakaze|南風 minamikaze|夜風 yokaze|潮風 shiokaze|そよ風 soyokaze|向かい風 mukaikaze|追い風 oikaze|風見鶏 kazamidori|風向き kazamuki
    んな[風] fuu|いう[風] fuu
    笑い声 waraigoe|歌声 utagoe|話し声 hanashigoe|泣き声 nakigoe|鳴き声 nakigoe|呼び声 yobigoe|叫び声 sakebigoe|鼻歌 hanauta
    誕生日 tanjoubi|記念日 kinenbi|曜日 youbi|命日 meinichi
    世界中 sekaijuu|世界中全部 sekaijuu zenbu|街中 machijuu|町中 machijuu|国中 kunijuu|年中 nenjuu|部屋中 heyajuu|家中 iejuu|学校中 gakkoujuu|夜中 yonaka|真夜中 mayonaka|最中 saichuu
    往生際 oujougiwa|土俵際 dohyougiwa|窓際 madogiwa|散り際 chirigiwa|瀬戸際 setogiwa|別れ際 wakaregiwa|水際 mizugiwa|帰り際 kaerigiwa|去り際 sarigiwa|死に際 shinigiwa|引き際 hikigiwa|手際 tegiwa|目の[際] kiwa
    予想通り yosoudoori|元通り motodoori|いつも[通り] doori|思い通り omoidoori|期待通り kitaidoori|言葉通り kotobadoori|望み通り nozomidoori|人通り hitodoori|裏通り uradoori|表通り omotedoori|大通り oodoori|文字通り mojidoori|約束通り yakusokudoori|予定通り yoteidoori|想像通り souzoudoori
    綺麗事 kireigoto|奇麗事 kireigoto|きれい事 kireigoto|心配事 shinpaigoto|隠し事 kakushigoto|出来事 dekigoto|願い事 negaigoto|考え事 kangaegoto|悩み事 nayamigoto|秘め事 himegoto|戯言 tawagoto|悪戯 itazura|愛言葉 aikotoba|合言葉 aikotoba
    僕等 bokura|我等 warera|君等 kimira|俺等 orera|彼等 karera|此処 koko|其処 soko|其れ sore|其の sono|其んな sonna|此の kono|此れ kore|貴方 anata|貴女 anata|貴男 anata|樹々 kigi|木々 kigi
    心模様 kokoromoyou|空模様 soramoyou|人模様 hitomoyou|罪人 tsumibito|恋人探し koibito sagashi|宝物 takaramono|宝者 takaramono|誕生 tanjou|生まれたて umaretate|産まれたて umaretate
    お気に入り okiniiri|気に[入] i|お人好し ohitoyoshi|相も変わらず aimo kawarazu|有耶無耶 uyamuya|社会人 shakaijin|変貌 henbou|上辺 uwabe|火傷 yakedo|正気 shouki|身支度 mijitaku|望遠鏡 bouenkyou|万華鏡 mangekyou|土曜日 doyoubi|心配性 shinpaishou|出突っ張り dezuppari|大逸れ daisore|素振り soburi|須く subekaraku|既に sudeni|千切れ chigire|千断れ chigire|途切れ togire|四季 shiki
    実を[結]ば musuba|[実]を結 mi|実る minoru|実っ minotsu|数え kazoe|[数]ある kazu|足掻 aga
    違く chigaku|違くて chigakute|溢れ落ち kobore ochi|零れ kobore|描き足 kakita|[担]いで katsu|[担]いだ katsu|哂い warai|哂っ wara~tsu|嗤い warai|嗤っ wara~tsu|嘲笑っ azawara~tsu|嘲笑う azawarau|微笑み hohoemi|微笑ん hohoen|微笑む hohoemu|微笑っ wara~tsu
    瞬い matatai|瞬く matataku|瞬か matataka|穿っ uga~tsu|齧り kajiri|齧っ kaji~tsu|移り[行] yu|移ろ utsuro|行く末 yukusue|行方 yukue|行き交 yukika|行き違 ikichiga
    如何せん ikansen|如何して doushite|如何か douka|如何にも ikanimo|如何しよ doushiyo|今更 imasara|今頃 imagoro|昨夜 yuube
    強い tsuyoi|強く tsuyoku|強さ tsuyosa|強き tsuyoki|強ば kowaba|強張 kowaba|強が tsuyoga|力強 chikarazuyo|心強 kokorozuyo|強か shitataka
    優し yasashi|優れ sugure|運ば hakoba|運ん hakon|運び hakobi|運ぶ hakobu|失っ ushina~tsu|失う ushinau|失い ushinai|失わ ushinawa|失し nakushi|失く naku|辛い tsurai|辛く tsuraku|辛さ tsurasa|辛か tsuraka
    愛しい itoshii|愛しの itoshi no|愛しき itoshiki|愛しさ itoshisa|愛しく itoshiku|愛お itoo|愛し君 itoshi kimi|愛し[合] a
    抱き daki|抱か daka|抱け dake|抱っこ dakko|抱いて daite|抱いた daita|抱いち daichi|胸に[抱]い ida|夢を[抱]い ida|夢[抱]い ida|想いを[抱]い ida|思いを[抱]い ida|希望を[抱]い ida|心に[抱]い ida|不安を[抱]い ida|憧れを[抱]い ida|勇気を[抱]い ida
    放っておい houtteoi|放っとい hottoi|放っとけ hottoke|放ったらかし hottarakashi
    灯す tomosu|灯し tomoshi|灯せ tomose|灯る tomoru|灯っ tomo~tsu|灯火 tomoshibi|街灯 gaitou|街[灯]り akari|が[灯]り tomo|灯り akari
    皆さん minasan|皆様 minasama|皆で minna de|皆が minna ga|皆の minna no|皆に minna ni|皆も minna mo|皆は minna wa|皆を minna o
    時々 tokidoki|時折 tokiori|肩を[抱]い da|肩を[抱]く da|待ち伏せ machibuse|八百万の yaoyorozu no|黄泉 yomi|[行き]場 iki|[行き]止ま iki|[行き]着 iki|沈丁花 jinchouge|矢っ張り yappari
    永久に towa ni|永遠 eien|鐘の[音] ne|虫の[音] ne|音色 neiro|音沙汰 otosata
    向日葵 himawari|紫陽花 ajisai|蒲公英 tanpopo|海月 kurage|硝子 garasu|煙草 tabako|珈琲 koohii|薔薇 bara|百合 yuri|秋桜 kosumosu|彼岸花 higanbana|金木犀 kinmokusei|陽炎 kagerou|東雲 shinonome|十六夜 izayoi|木漏れ日 komorebi|陽だまり hidamari|日向 hinata|水面 minamo|海原 unabara|彼方 kanata|天の川 amanogawa|欠片 kakera|玩具 omocha|台詞 serifu|科白 serifu|面影 omokage|裸足 hadashi|眩暈 memai|目眩 memai|雨音 amaoto|雨宿り amayadori|雨雲 amagumo|雨粒 amatsubu|五月雨 samidare|梅雨 tsuyu|雨上がり ameagari|雪解け yukidoke|眼差し manazashi|眼鏡 megane|手繰 tagu|掌 tenohira|人混み hitogomi|人込み hitogomi|居心地 igokochi|心地 kokochi|心底 shinsoko|空回り karamawari|空っぽ karappo|田舎 inaka|故郷 furusato|大人 otona|上手く umaku|美味し oishi|常世 tokoyo|鎗ヶ崎 yarigasaki|傷跡 kizuato|傷痕 kizuato|足跡 ashiato|仕合わせ shiawase|倖せ shiawase|刹那 setsuna|白昼夢 hakuchuumu|走馬灯 soumatou|蜃気楼 shinkirou|銀色 giniro|金色 kin'iro|赤色 akairo|青色 aoiro|黄色 kiiro|茜色 akaneiro|虹色 nijiiro|桃色 momoiro|鈍色 nibiiro|灰色 haiiro|空色 sorairo|水色 mizuiro|虚空 kokuu|安楽浄土 anraku joudo|厄払い yakubarai
    """

    /// One kanji on its own, as the tokenizer's word, not after another
    /// kanji or a number: its sung reading, never a compound's.
    private static let lone: [String: String] = {
        let list = """
        風 kaze|顔 kao|鏡 kagami|先 saki|空 sora|時 toki|声 koe|胸 mune|奥 oku|涙 namida|傷 kizu|罪 tsumi|嘘 uso|扉 tobira|翼 tsubasa|羽 hane|鳥 tori|虹 niji|雲 kumo|星 hoshi|海 umi|波 nami|砂 suna|道 michi|街 machi|町 machi|国 kuni|森 mori|川 kawa|花 hana|火 hi|水 mizu|雪 yuki|雨 ame|光 hikari|影 kage|闇 yami|朝 asa|夜 yoru|昼 hiru|夢 yume|恋 koi|命 inochi|魂 tamashii|息 iki|肌 hada|髪 kami|指 yubi|手 te|腕 ude|肩 kata|足 ashi|脚 ashi|目 me|耳 mimi|口 kuchi|唇 kuchibiru|体 karada|躰 karada|音 oto|歌 uta|唄 uta|靴 kutsu|傘 kasa|駅 eki|窓 mado|壁 kabe|旅 tabi|春 haru|夏 natsu|秋 aki|冬 fuyu|前 mae|上 ue|右 migi|左 hidari|横 yoko|外 soto|中 naka|底 soko|誰 dare|彼 kare|僕 boku|俺 ore|人 hito|奴 yatsu|友 tomo|鐘 kane|針 hari|糸 ito|檻 ori|宴 utage|鋼 hagane|棘 toge|姿 sugata|幻 maboroshi|力 chikara|穴 ana|灰 hai|煙 kemuri|嵐 arashi|霧 kiri|雫 shizuku|滴 shizuku|氷 koori|泡 awa|島 shima|丘 oka|坂 saka|種 tane|他 hoka|術 sube|灯 tomoshibi|数 kazu|淵 fuchi|色 iro|値 ne|刃 yaiba|癖 kuse|形 katachi|度 tabi|皆 minna|類 rui|傍 soba|側 soba|熱 netsu|塵 chiri|殻 kara|眼 me|瞳 hitomi|隣 tonari|背中 senaka|心 kokoro
        """
        return Dictionary(list.split(whereSeparator: { $0 == "|" || $0.isNewline }).compactMap(pair), uniquingKeysWith: { first, _ in first })
    }()

    static func lone(_ word: String) -> String? { lone[word] }

    /// Words 側 is a side of (向こう側 gawa) though they end in kana.
    static let sided: Set<String> = ["向こう", "むこう", "こちら", "そちら", "あちら", "どちら", "こっち", "そっち", "あっち", "どっち", "うち", "そと"]

    /// Simplified Chinese characters as Japanese writes them: lyrics from
    /// Chinese sources often have them in Japanese lines (强い, 时は).
    /// Only ones Japanese has no use for itself.
    static let japaneseForms: [UInt16: UInt16] = {
        let pairs = """
        强強优優时時见見过過颜顔谁誰闻聞响響梦夢爱愛远遠离離泪涙伤傷飞飛鸟鳥风風间間铃鈴钟鐘际際决決华華话話语語说説读読书書东東车車马馬鱼魚开開关関门門问問头頭实実现現诉訴认認记記试試诚誠运運进進从従终終给給结結绝絶绊絆续続线線绿緑缘縁纯純红紅约約练練细細织織经経纸紙绘絵编編级級贵貴负負败敗买買卖売费費赠贈轮輪轻軽转転较較辉輝载載连連违違选選适適遗遺迟遅边辺达達还還长長阳陽阴陰陆陸难難顺順须須预預题題饮飲饭飯鲜鮮齿歯历歴压圧单単变変圆円块塊坏壊场場处処备備复復奋奮层層岁歳岛島带帯归帰录録忆憶忧憂怀懐态態恶悪悬懸惊驚惯慣战戦户戸执執扩拡扫掃护護报報拟擬拥擁择択挥揮据拠摇揺敌敵无無显顕晓暁术術机機杀殺杂雑权権极極构構枪槍树樹样様桥橋检検欢歓毁毀气気汉漢沉沈泽沢洁潔浓濃浊濁测測济済涂塗润潤渗滲满満滨浜灭滅灵霊烂爛热熱烟煙烦煩烧焼牵牽犹猶猎猟环環疗療盘盤监監确確祸禍种種积積穷窮竞競笔筆简簡类類紧緊纪紀网網罗羅罚罰罢罷职職联聯肤膚胆胆脑脳脸瞼舰艦艺芸节節荣栄药薬萤蛍补補裤袴观観规規视視觉覚触触订訂讨討许許设設访訪证証评評词詞译訳诞誕诱誘调調谜謎谢謝责責质質贪貪贫貧贯貫资資赏賞赞賛趋趨跃躍践践躯躯输輸迁遷迹跡递逓逊遜邮郵邻隣酱醤释釈针針钉釘钝鈍钢鋼钥鑰银銀销銷锁鎖锈錆错錯镜鏡闪閃闭閉闲閑闹鬧队隊阶階险険隐隠静静韵韻页頁顶頂项項领領频頻顾顧饿餓驱駆验験骂罵骗騙鸣鳴鸽鴿龙竜
        """.filter { !$0.isWhitespace }.utf16
        let units: [UInt16] = Array(pairs)
        var forms: [UInt16: UInt16] = [:]
        for at in stride(from: 0, to: units.count - 1, by: 2) {
            let from: UInt16 = units[at], to: UInt16 = units[at + 1]
            if from != to, forms[from] == nil { forms[from] = to }
        }
        return forms
    }()

    /// Kanji that go with 今 in one word (今日, 今夜); before any other it is ima.
    private static let withNow = Set("日年夜宵朝月週度回後更頃晩生世時昔尚際季期昼風".utf16)

    private struct Entry { var units: [UInt16]; var from: Int; var length: Int; var reading: String }

    /// The entries by their first unit, longest first.
    private static let table: [UInt16: [Entry]] = {
        var table: [UInt16: [Entry]] = [:]
        for item in entries.split(whereSeparator: { $0 == "|" || $0.isNewline }) {
            guard let (word, reading) = pair(item) else { continue }
            let plain = word.filter { $0 != "[" && $0 != "]" }
            let before = word.contains("[") ? word.prefix { $0 != "[" }.utf16.count : 0
            let target = word.contains("[") ? word.drop { $0 != "[" }.dropFirst().prefix { $0 != "]" }.utf16.count : plain.utf16.count
            let units = Array(plain.utf16)
            table[units[0], default: []].append(Entry(units: units, from: before, length: target, reading: reading))
        }
        return table.mapValues { $0.sorted { $0.units.count > $1.units.count } }
    }()

    private static func pair(_ item: Substring) -> (String, String)? {
        let item = item.trimmingCharacters(in: .whitespaces)
        guard let gap = item.firstIndex(of: " ") else { return nil }
        return (String(item[..<gap]), String(item[item.index(after: gap)...]))
    }

    private static func isKanji(_ unit: UInt16) -> Bool { (0x4E00...0x9FFF).contains(unit) || unit == 0x3005 }

    /// The readings for a line, in order and never overlapping. A longer
    /// entry wins over the ones inside it.
    static func matches(in units: [UInt16]) -> [Match] {
        var found: [(match: Match, weight: Int)] = []
        for start in units.indices {
            for entry in table[units[start]] ?? [] where start + entry.units.count <= units.count {
                guard zip(entry.units.indices, entry.units).allSatisfy({ units[start + $0] == $1 }) else { continue }
                found.append((Match(location: start + entry.from, length: entry.length, reading: entry.reading), entry.units.count))
            }
            // 今 before a word of its own (今愛を, 今春が).
            if units[start] == 0x4ECA, start + 1 < units.count, isKanji(units[start + 1]), !withNow.contains(units[start + 1]) {
                found.append((Match(location: start, length: 1, reading: "ima"), 1))
            }
            // A verb begun: 動き出そう ugokidasou, but 涙が出そう namida ga desou.
            if units[start] == 0x51FA, start > 0, start + 1 < units.count, "きりいしちみびけえれめせべげ".utf16.contains(units[start - 1]),
               let next = ["さ": "dasa", "し": "dashi", "す": "dasu", "せ": "dase", "そ": "daso"][String(utf16CodeUnits: [units[start + 1]], count: 1)] {
                found.append((Match(location: start, length: 2, reading: next, joins: true), 2))
            }
        }
        var taken: [Match] = []
        for (match, _) in found.sorted(by: { ($0.weight, $1.match.location) > ($1.weight, $0.match.location) })
        where taken.allSatisfy({ match.location + match.length <= $0.location || $0.location + $0.length <= match.location }) {
            taken.append(match)
        }
        return taken.sorted { $0.location < $1.location }
    }
}
