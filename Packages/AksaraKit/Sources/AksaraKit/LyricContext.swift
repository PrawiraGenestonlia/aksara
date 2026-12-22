import Foundation

/// A small nearest-prototype classifier. Language-independent concept IDs
/// bridge short passages to the English sentence encoder on all three devices.
/// Phrases are examples, not full translations. With no evidence it abstains.
public enum LyricContext {
  public struct Reading: Sendable {
    public let mood: SongReading.Mood
    public let confidence, valence: Double
    public let image: String
  }
  private struct Cluster: Sendable {
    let mood: SongReading.Mood
    let valence: Double
    let image: String
    let samples: [String]
    init(_ mood: SongReading.Mood, _ valence: Double, _ image: String, _ examples: String) {
      self.mood = mood
      self.valence = valence
      self.image = image
      self.samples = examples.split(separator: "|").map(String.init)
    }
  }
  private static let clusters: [Cluster] = [
    Cluster(
      .longing, -0.76, "We are parting at the station, a last farewell before the train leaves.",
      "別離|離別|分離|分离|分開|分开|放手|不能在一起|各自|離去|离去|道別|道别|再見|再见|分かれ道|別れ|안녕히|헤어져|perpisahan|berakhir|akhir cerita|akhiri|mengakhiri|kita berbeda|tak bisa bersama|tak mungkin bersama|sampai di sini|harus pergi|tak lagi bersama|selamat tinggal|berpisah|berlalu|menghilang|pamit|it's over|goodbye|letting go|part ways|leave me"
    ),
    Cluster(
      .longing, -0.67, "By the winter window I regret the words I could not say.",
      "無奈|无奈|無法|无法|後悔|后悔|來不及|来不及|對不起|对不起|太遲|太迟|太晚|錯過|错过|ごめん|미안해|maafkan|maaf|menyesal|salahku|salahmu|tak sanggup|tak mampu|tak berdaya|apa dayaku|tak bisa|tak mungkin|jangan pergi|lo siento|i'm sorry|forgive me|too late|regret"
    ),
    Cluster(
      .longing, -0.86, "An empty room, I lost you and you are never coming back.",
      "失去|失去了|遺失|遗失|不再愛|不再爱|不愛我|不爱我|沒有你|没有你|回不去|離開我|离开我|分手|失戀|失恋|再也沒有|再也没有|不會回來|不会回来|心碎|無法挽回|无法挽回|心痛|告別|告别|さよなら|失った|いない|もう会えない|戻れない|떠난|이별|없어|잃어버린|tanpamu|tanpa dirimu|tanpa kamu|tanpa cinta|kehilangan|kau pergi|patah hati|berpisah|tak lagi cinta|tak kembali|tidak lagi|sin ti|te perdí|ya no me amas|sans toi|perdu|without you|no longer love|lost you|never coming back|don't love me|not in love|left me|we broke up"
    ),
    Cluster(
      .longing, -0.51, "Alone at dusk, remembering you, an old photograph, a distant light.",
      "想念|想你|懷念|怀念|回憶|回忆|從前|从前|曾經|曾经|思念|想起你|那些年|記得|记得|當年|当年|好想|一個人|一个人|孤單|孤单|寂寞|眼淚|眼泪|流淚|流泪|遺憾|遗憾|等不到|捨不得|舍不得|忘不了|後悔|后悔|想い出|思い出|会いたい|寂しい|涙|그리워|보고 싶어|눈물|추억|rindu|merindukan|kenangan|teringat|menanti|kesepian|sendiri|sepi|masih ingat|air mata|te extraño|te echo de menos|recuerdo|tu me manques|missing you|miss you|used to be|once upon a time|old photographs"
    ),
    Cluster(
      .warmth, 0.62, "I found my way home, lights in the window, I am not alone anymore.",
      "不再寂寞|不再孤獨|不再孤独|不再想念|不再孤單|不再孤单|不再難過|不再难过|不再哭|不再分離|不再分离|ひとりじゃない|이젠 괜찮아|tidak lagi sendiri|tak lagi sendiri|tak sendiri|pulang ke rumah|found my way home|not lonely anymore|no longer alone|no longer lonely|never alone"
    ),
    Cluster(
      .warmth, 0.58, "A warm light, finally together and safe in your arms.",
      "我愛你|我爱你|相愛|相爱|幸福|一起走|在一起|手牽手|手牵手|擁抱|拥抱|溫暖|温暖|相伴|擁有你|拥有你|陪著我|陪着我|不再孤單|不再孤单|不再寂寞|回到我身邊|回到我身边|幸せ|愛してる|抱きしめ|一緒に|사랑해|행복|함께|bahagia|bersamamu|bersama|cintaku|mencintai|pelukan|jatuh cinta|sayangku|tak lagi sendiri|te amo|te quiero|feliz|je t'aime|not alone|no longer lonely|finally together|in your arms"
    ),
    Cluster(
      .warmth, 0.85, "Friends under lanterns, dancing together in celebration.",
      "慶祝|庆祝|歡笑|欢笑|團圓|团圆|快樂|快乐|派對|派对|共舞|狂歡|狂欢|燈籠|灯笼|祝い|祭り|축제|pesta|gembira|bernyanyi bersama|celebration|dancing together"
    ),
    Cluster(
      .water, -0.10, "The tide rises, rain on a window, boats on the water.",
      "海面|海洋|大海|海浪|潮汐|海邊|海边|下雨|雨過|雨过|細雨|细雨|雨滴|河流|輕舟|轻舟|波浪|海岸|雨音|바다|빗속|파도|laut|ombak|hujan|sungai|pantai|lluvia|marée"
    ),
    Cluster(
      .night, -0.06, "Silent stars and the moon in a dark sky.",
      "月光|星星|星空|星辰|黑夜|夜裡|夜里|午夜|夜空|深夜|夢中|梦中|夜晚|月明かり|星空|달빛|별빛|밤하늘|malam|bintang|rembulan|bulan|noche|étoiles"
    ),
    Cluster(
      .earth, 0.22, "Petals and sunlit leaves drifting through a garden.",
      "花開|花开|花瓣|春天|櫻花|樱花|花園|花园|森林|綠葉|绿叶|陽光|阳光|桜|木漏れ日|꽃잎|숲속|bunga|taman|hutan|matahari|jardín"),
    Cluster(
      .force, 0.08, "A storm of fire, the crowd roars, a band on stage.",
      "燃燒|燃烧|怒火|暴風|暴风|吶喊|呐喊|戰鬥|战斗|瘋狂|疯狂|爆發|爆发|燃える|叫べ|불타|소리쳐|membara|berjuang|berteriak|api|gritar"),
    Cluster(
      .flight, 0.35, "Birds spread their wings high above the clouds.",
      "自由|飛翔|飞翔|翅膀|飛走|飞走|雲端|云端|飛び|翼を|날개|자유|terbang|bebas|sayap|volar"),
    Cluster(
      .city, -0.1, "The last train through a city of neon and wet streets.",
      "街燈|街灯|街道|霓虹|城市|末班車|末班车|火車|火车|車站|车站|列車|列车|公路|電車|街角|기차|거리|도시|kota|jalan|kereta|ciudad"),
    Cluster(
      .quiet, 0.01, "A quiet breath, a whisper in a still room.",
      "安靜|安静|寧靜|宁静|沉默|輕輕|轻轻|慢慢|呼吸|晚安|靜靜|静静|静か|眠り|고요|조용|tenang|pelan|sunyi|hening|silencio"),
  ]

  /// A lyric can grieve on a railway platform. Do not throw away the place
  /// when the emotional phrase wins the classifier, or invent one from grief.
  public enum Setting: String, CaseIterable, Sendable {
    case railway, rain, harbour, coast, moon, flowers, skyline, lanterns, dancing, theatre,
      stage, mountains, forest, winter, flight, photograph, room, waves, desert, fireflies, stars,
      dawn, cinema, sanctuary, orchard, motorway, fireworks, dystopia, undead
    fileprivate var examples: String {
      switch self {
      case .railway:
        "train|trains|railway|station|platform|tram|kereta|stasiun|車站|车站|火車|火车|列車|列车|月台|站台|地鐵|地铁|末班車|末班车|電車|終電|기차|열차|tren"
      case .rain:
        "rain|rainfall|raindrops|raining|downpour|hujan|gerimis|下雨|雨滴|雨中|淋雨|雨後|雨后|大雨|細雨|细雨|雨天|雨聲|雨音|빗방울|빗속|lluvia"
      case .harbour:
        "harbour|harbor|boats|boat|ship|sailing|sailboat|perahu|pelabuhan|港口|海港|漁船|渔船|小船|小舟|出航|船出|항구"
      case .coast: "beach|sand|coast|shore|pantai|海灘|海滩|沙灘|沙滩|海邊|海边|海岸|海辺|해변|playa"
      case .moon: "moon|moonlight|lunar|rembulan|bulan|月光|月亮|明月|月色|月明かり|달빛|luna"
      case .flowers:
        "cherry blossoms|blossoms|petal|petals|flowers|kelopak|bunga|花瓣|櫻花|樱花|花開|花开|落花|枝頭|桜花|桜の|벚꽃|꽃잎"
      case .skyline: "city|skyline|neon|avenue|kota|城市|街燈|街灯|霓虹|都市|街角|街道|渋谷|서울|도시"
      case .lanterns: "lantern|lanterns|lampion|燈籠|灯笼|花燈|花灯|元宵|燈火|灯火|提灯|등불"
      case .dancing: "dance|dancing|disco|party|pesta|menari|派對|派对|跳舞|共舞|舞池|舞廳|舞厅|踊り|ダンス|춤을|bailar"
      case .theatre: "theater|theatre|curtains|curtain|tirai|劇院|剧院|劇場|剧场|幕布|幕後|開幕|극장"
      case .stage: "band|concert|stage|crowd|konser|panggung|舞台|演唱會|演唱会|觀眾|观众|演奏|ステージ|무대"
      case .mountains: "mountain|mountains|valley|peak|gunung|山頂|山顶|山谷|高山|山脈|山脉|山道|산길"
      case .forest: "forest|pines|woods|trees|hutan|樹林|树林|綠葉|绿叶|森林|松林|木漏れ日|숲속"
      case .winter: "winter|snow|snowing|snowflakes|salju|冬天|冬季|下雪|大雪|初雪|雪花|冬の|雪が|겨울"
      case .flight: "fly|wings|airplane|aircraft|clouds|terbang|sayap|飛翔|飞翔|飛機|飞机|翅膀|雲端|云端|翼を|날개"
      case .photograph: "photograph|photographs|pictures|picture|foto|照片|相片|老照片|相簿|相册|写真|사진"
      case .room: "bedroom|empty room|blinds|kamar|房間|房间|空房|窗簾|窗帘|部屋|빈방"
      case .waves: "ocean|sea|tides|tide|waves|wave|laut|ombak|潮汐|浪花|海浪|波浪|大海|海風|海风|海面|海洋|波の|바다|파도"
      case .desert: "desert|dunes|gurun|沙漠|沙丘|荒漠|砂漠|사막"
      case .fireflies: "firefly|fireflies|螢火|萤火|蛍の|반딧불"
      case .stars: "stars|starlight|galaxy|bintang|星辰|星空|星星|星光|星座|銀河|银河|星河|별빛"
      case .dystopia: "dystopia|dystopian|wasteland|末日废墟|末日廢墟"
      case .undead: "zombie|zombies|undead|丧尸|喪屍|ゾンビ"
      case .cinema: "cinema|movie|movies|film|projector|rewind|bioskop|pellicule|电影|電影|映画|영화"
      case .sanctuary:
        "cathedral|chapel|hymn|prayer|pray|church|hallelujah|doa|gereja|教堂|祈祷|祈禱|祈り|기도"
      case .orchard: "orchard|harvest|vineyard|apples|peaches|panen|kebun|果园|果園|果樹園|收获|收穫|과수원"
      case .motorway: "motorway|highway|freeway|autobahn|speedway|headlights|高速公路|公路|高速道路|고속도로"
      case .fireworks: "fireworks|firework|firecrackers|confetti|kembang api|煙花|烟花|花火|불꽃놀이"
      case .dawn: "sunset|sunrise|horizon|dawn|senja|fajar|夕陽|夕阳|日落|天亮|黎明|清晨|日出|朝日|노을"
      }
    }
  }
  private static let settingIndex: [String: Setting] = {
    var result = [String: Setting]()
    for setting in Setting.allCases {
      for example in setting.examples.split(separator: "|") {
        let words = tokens(String(example))
        result[words.joined(separator: " ")] = setting
      }
    }
    return result
  }()
  public static func settings(in line: String) -> Set<Setting> {
    Set(features(tokens(String(line.prefix(240)))).compactMap { settingIndex[$0] })
  }

  private struct Example: Sendable {
    let cluster: Int
    let terms: Set<String>
    let length: Int
  }
  private static func tokens(_ text: String) -> [String] {
    var out = [String]()
    var word = ""
    func flush() {
      if !word.isEmpty {
        out.append(word)
        word = ""
      }
    }
    for c in text.lowercased() {
      if !c.isLetter && c != "'" && c != "’" {
        flush()
      } else if (c.unicodeScalars.first?.value ?? 0) >= 0x3040 {
        flush()
        out.append(String(c))
      } else {
        word.append(c == "’" ? "'" : c)
      }
    }
    flush()
    return out
  }
  private static func features(_ words: [String]) -> Set<String> {
    var terms = Set<String>()
    for i in words.indices {
      if words[i].count > 1 { terms.insert(words[i]) }
      if i > 0 { terms.insert(words[i - 1] + " " + words[i]) }
      if i > 1 { terms.insert(words[i - 2] + " " + words[i - 1] + " " + words[i]) }
    }
    return terms
  }
  private static let examples: [Example] = clusters.enumerated().flatMap { i, c in
    c.samples.map { phrase in
      let words = tokens(phrase)
      return Example(cluster: i, terms: features(words), length: words.count)
    }
  }
  private static let index: [String: [Int]] = {
    var map = [String: [Int]]()
    for i in examples.indices {
      for f in examples[i].terms { map[f, default: []].append(i) }
    }
    return map
  }()
  public static func read(_ line: String) -> Reading? {
    let terms = features(tokens(String(line.prefix(240))))
    var found = [Int: Int]()
    for term in terms { for i in index[term] ?? [] { found[i, default: 0] += 1 } }
    var best = 0.0
    var selected: Cluster?
    for i in found.keys.sorted() {
      let item = examples[i]
      let coverage = Double(found[i] ?? 0) / Double(item.terms.count)
      guard coverage >= 0.66 else { continue }
      let cluster = clusters[item.cluster]
      let score =
        coverage
        * (0.49 + min(0.46, Double(item.length) * 0.113)
          + abs(cluster.valence) * 0.115)
      if score > best {
        selected = cluster
        best = score
      }
    }
    guard let selected else { return nil }
    return Reading(
      mood: selected.mood, confidence: min(1, best), valence: selected.valence,
      image: selected.image)
  }
}
