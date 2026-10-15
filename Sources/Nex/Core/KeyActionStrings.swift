import Foundation

/// Strings for per-key actions: layers, output kinds, the UK preset and the
/// Linux export. Kept apart from `KeyRemapStrings` so each stays readable.
struct KeyActionStrings {
    let layerNormal: String
    let layerShift: String
    let layerAltGr: String
    let kindUnchanged: String
    let kindKey: String
    let kindText: String
    let kindShortcut: String
    let kindOpen: String
    let kindRun: String
    let macCommandPlaceholder: String
    let linuxCommandPlaceholder: String
    let textPlaceholder: String
    let openPlaceholder: String
    let chooseButton: String
    let spareCountFormat: String
    let overflowWarning: String
    let needsAccessibility: String
    let presetUK: String
    let presetCaption: String
    let exportButton: String
    let exportCaption: String
    let passwordNote: String
}

extension FeatureStrings {
    static func keyAction(_ language: AppLanguage) -> KeyActionStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension KeyActionStrings {
    static let enUS = KeyActionStrings(
        layerNormal: "Pressed",
        layerShift: "With Shift",
        layerAltGr: "With Alt Gr",
        kindUnchanged: "Unchanged",
        kindKey: "Key",
        kindText: "Type text",
        kindShortcut: "Shortcut",
        kindOpen: "Open",
        kindRun: "Run command",
        macCommandPlaceholder: "Mac command",
        linuxCommandPlaceholder: "Linux command (optional)",
        textPlaceholder: "Text to type",
        openPlaceholder: "App, file or URL",
        chooseButton: "Choose…",
        spareCountFormat: "Custom keys: %d of %d used",
        overflowWarning: "Some keys have no free slot left and act as plain keys.",
        needsAccessibility: "Symbols, text and shortcuts need Accessibility. Until then those keys act as plain keys.",
        presetUK: "Match printed UK symbols",
        presetCaption: "Shift and Alt Gr type what the keycaps show: \" £ @ # ~ € ¬",
        exportButton: "Export for Ubuntu…",
        exportCaption: "Saves a script that installs keyd and sets this keyboard up the same way on Linux.",
        passwordNote: "Plain key swaps also work in password fields. Symbols, text and shortcuts do not."
    )

    static let ptBR = KeyActionStrings(
        layerNormal: "Pressionada",
        layerShift: "Com Shift",
        layerAltGr: "Com Alt Gr",
        kindUnchanged: "Sem mudança",
        kindKey: "Tecla",
        kindText: "Digitar texto",
        kindShortcut: "Atalho",
        kindOpen: "Abrir",
        kindRun: "Executar comando",
        macCommandPlaceholder: "Comando no Mac",
        linuxCommandPlaceholder: "Comando no Linux (opcional)",
        textPlaceholder: "Texto a digitar",
        openPlaceholder: "App, arquivo ou URL",
        chooseButton: "Escolher…",
        spareCountFormat: "Teclas personalizadas: %d de %d em uso",
        overflowWarning: "Algumas teclas ficaram sem vaga livre e funcionam como teclas comuns.",
        needsAccessibility: "Símbolos, texto e atalhos precisam de Acessibilidade. Até lá essas teclas funcionam como teclas comuns.",
        presetUK: "Usar os símbolos impressos (Reino Unido)",
        presetCaption: "Shift e Alt Gr digitam o que as teclas mostram: \" £ @ # ~ € ¬",
        exportButton: "Exportar para Ubuntu…",
        exportCaption: "Salva um script que instala o keyd e configura este teclado do mesmo jeito no Linux.",
        passwordNote: "Trocas simples de tecla também valem em campos de senha. Símbolos, texto e atalhos não."
    )

    static let tr = KeyActionStrings(
        layerNormal: "Basılınca",
        layerShift: "Shift ile",
        layerAltGr: "Alt Gr ile",
        kindUnchanged: "Değişmedi",
        kindKey: "Tuş",
        kindText: "Metin yaz",
        kindShortcut: "Kısayol",
        kindOpen: "Aç",
        kindRun: "Komut çalıştır",
        macCommandPlaceholder: "Mac komutu",
        linuxCommandPlaceholder: "Linux komutu (isteğe bağlı)",
        textPlaceholder: "Yazılacak metin",
        openPlaceholder: "Uygulama, dosya veya URL",
        chooseButton: "Seç…",
        spareCountFormat: "Özel tuşlar: %d / %d kullanımda",
        overflowWarning: "Bazı tuşlara boş yer kalmadı, normal tuş gibi çalışıyorlar.",
        needsAccessibility: "Semboller, metin ve kısayollar Erişilebilirlik izni ister. O zamana kadar bu tuşlar normal çalışır.",
        presetUK: "Basılı İngiliz (UK) sembollerini kullan",
        presetCaption: "Shift ve Alt Gr tuş üzerindekini yazar: \" £ @ # ~ € ¬",
        exportButton: "Ubuntu için dışa aktar…",
        exportCaption: "keyd kuran ve bu klavyeyi Linux’ta aynı şekilde ayarlayan bir betik kaydeder.",
        passwordNote: "Basit tuş değişimleri parola alanlarında da çalışır. Semboller, metin ve kısayollar çalışmaz."
    )

    static let ru = KeyActionStrings(
        layerNormal: "Нажатие",
        layerShift: "С Shift",
        layerAltGr: "С Alt Gr",
        kindUnchanged: "Без изменений",
        kindKey: "Клавиша",
        kindText: "Ввести текст",
        kindShortcut: "Сочетание",
        kindOpen: "Открыть",
        kindRun: "Выполнить команду",
        macCommandPlaceholder: "Команда для Mac",
        linuxCommandPlaceholder: "Команда для Linux (необязательно)",
        textPlaceholder: "Текст для ввода",
        openPlaceholder: "Приложение, файл или URL",
        chooseButton: "Выбрать…",
        spareCountFormat: "Особые клавиши: занято %d из %d",
        overflowWarning: "Для некоторых клавиш не хватило места, они работают как обычные.",
        needsAccessibility: "Символам, тексту и сочетаниям нужен доступ к Универсальному доступу. До тех пор эти клавиши работают как обычные.",
        presetUK: "Как напечатано (британская раскладка)",
        presetCaption: "Shift и Alt Gr вводят то, что на клавишах: \" £ @ # ~ € ¬",
        exportButton: "Экспорт для Ubuntu…",
        exportCaption: "Сохраняет скрипт, который ставит keyd и настраивает эту клавиатуру так же в Linux.",
        passwordNote: "Простые замены клавиш работают и в полях пароля. Символы, текст и сочетания нет."
    )

    static let es = KeyActionStrings(
        layerNormal: "Al pulsar",
        layerShift: "Con Shift",
        layerAltGr: "Con Alt Gr",
        kindUnchanged: "Sin cambios",
        kindKey: "Tecla",
        kindText: "Escribir texto",
        kindShortcut: "Atajo",
        kindOpen: "Abrir",
        kindRun: "Ejecutar comando",
        macCommandPlaceholder: "Comando en Mac",
        linuxCommandPlaceholder: "Comando en Linux (opcional)",
        textPlaceholder: "Texto a escribir",
        openPlaceholder: "App, archivo o URL",
        chooseButton: "Elegir…",
        spareCountFormat: "Teclas personalizadas: %d de %d en uso",
        overflowWarning: "Algunas teclas no tienen hueco libre y funcionan como teclas normales.",
        needsAccessibility: "Los símbolos, el texto y los atajos necesitan Accesibilidad. Hasta entonces esas teclas funcionan como normales.",
        presetUK: "Usar los símbolos impresos (Reino Unido)",
        presetCaption: "Shift y Alt Gr escriben lo que muestran las teclas: \" £ @ # ~ € ¬",
        exportButton: "Exportar para Ubuntu…",
        exportCaption: "Guarda un script que instala keyd y configura este teclado igual en Linux.",
        passwordNote: "Los cambios simples de tecla también funcionan en campos de contraseña. Símbolos, texto y atajos no."
    )

    static let de = KeyActionStrings(
        layerNormal: "Gedrückt",
        layerShift: "Mit Umschalt",
        layerAltGr: "Mit Alt Gr",
        kindUnchanged: "Unverändert",
        kindKey: "Taste",
        kindText: "Text tippen",
        kindShortcut: "Kurzbefehl",
        kindOpen: "Öffnen",
        kindRun: "Befehl ausführen",
        macCommandPlaceholder: "Befehl am Mac",
        linuxCommandPlaceholder: "Befehl unter Linux (optional)",
        textPlaceholder: "Zu tippender Text",
        openPlaceholder: "App, Datei oder URL",
        chooseButton: "Auswählen…",
        spareCountFormat: "Eigene Tasten: %d von %d belegt",
        overflowWarning: "Für manche Tasten ist kein Platz mehr frei, sie verhalten sich wie normale Tasten.",
        needsAccessibility: "Symbole, Text und Kurzbefehle brauchen Bedienungshilfen. Bis dahin verhalten sich diese Tasten normal.",
        presetUK: "Aufgedruckte UK-Symbole übernehmen",
        presetCaption: "Umschalt und Alt Gr tippen, was auf den Tasten steht: \" £ @ # ~ € ¬",
        exportButton: "Für Ubuntu exportieren…",
        exportCaption: "Speichert ein Skript, das keyd installiert und diese Tastatur unter Linux genauso einrichtet.",
        passwordNote: "Einfache Tastentausche gelten auch in Passwortfeldern. Symbole, Text und Kurzbefehle nicht."
    )

    static let fr = KeyActionStrings(
        layerNormal: "Appuyée",
        layerShift: "Avec Maj",
        layerAltGr: "Avec Alt Gr",
        kindUnchanged: "Inchangée",
        kindKey: "Touche",
        kindText: "Taper du texte",
        kindShortcut: "Raccourci",
        kindOpen: "Ouvrir",
        kindRun: "Lancer une commande",
        macCommandPlaceholder: "Commande Mac",
        linuxCommandPlaceholder: "Commande Linux (facultatif)",
        textPlaceholder: "Texte à taper",
        openPlaceholder: "App, fichier ou URL",
        chooseButton: "Choisir…",
        spareCountFormat: "Touches personnalisées : %d sur %d utilisées",
        overflowWarning: "Certaines touches n’ont plus d’emplacement libre et agissent comme des touches normales.",
        needsAccessibility: "Les symboles, le texte et les raccourcis demandent l’Accessibilité. D’ici là ces touches agissent normalement.",
        presetUK: "Reprendre les symboles imprimés (UK)",
        presetCaption: "Maj et Alt Gr tapent ce que montrent les touches : \" £ @ # ~ € ¬",
        exportButton: "Exporter pour Ubuntu…",
        exportCaption: "Enregistre un script qui installe keyd et règle ce clavier de la même façon sous Linux.",
        passwordNote: "Les simples échanges de touches marchent aussi dans les champs de mot de passe. Symboles, texte et raccourcis non."
    )

    static let it = KeyActionStrings(
        layerNormal: "Premuto",
        layerShift: "Con Maiusc",
        layerAltGr: "Con Alt Gr",
        kindUnchanged: "Invariato",
        kindKey: "Tasto",
        kindText: "Scrivi testo",
        kindShortcut: "Scorciatoia",
        kindOpen: "Apri",
        kindRun: "Esegui comando",
        macCommandPlaceholder: "Comando Mac",
        linuxCommandPlaceholder: "Comando Linux (facoltativo)",
        textPlaceholder: "Testo da scrivere",
        openPlaceholder: "App, file o URL",
        chooseButton: "Scegli…",
        spareCountFormat: "Tasti personalizzati: %d di %d in uso",
        overflowWarning: "Alcuni tasti non hanno più posti liberi e funzionano come tasti normali.",
        needsAccessibility: "Simboli, testo e scorciatoie richiedono Accessibilità. Fino ad allora quei tasti funzionano normalmente.",
        presetUK: "Usa i simboli stampati (UK)",
        presetCaption: "Maiusc e Alt Gr scrivono ciò che mostrano i tasti: \" £ @ # ~ € ¬",
        exportButton: "Esporta per Ubuntu…",
        exportCaption: "Salva uno script che installa keyd e imposta questa tastiera allo stesso modo su Linux.",
        passwordNote: "I semplici scambi di tasti valgono anche nei campi password. Simboli, testo e scorciatoie no."
    )

    static let ja = KeyActionStrings(
        layerNormal: "押したとき",
        layerShift: "Shift と",
        layerAltGr: "Alt Gr と",
        kindUnchanged: "変更なし",
        kindKey: "キー",
        kindText: "テキストを入力",
        kindShortcut: "ショートカット",
        kindOpen: "開く",
        kindRun: "コマンドを実行",
        macCommandPlaceholder: "Mac のコマンド",
        linuxCommandPlaceholder: "Linux のコマンド (任意)",
        textPlaceholder: "入力するテキスト",
        openPlaceholder: "アプリ、ファイル、URL",
        chooseButton: "選択…",
        spareCountFormat: "カスタムキー: %d / %d 使用中",
        overflowWarning: "空きがないため、一部のキーは通常のキーとして動作します。",
        needsAccessibility: "記号、テキスト、ショートカットにはアクセシビリティが必要です。許可されるまでは通常のキーとして動作します。",
        presetUK: "刻印どおりの UK 記号にする",
        presetCaption: "Shift と Alt Gr でキーの刻印どおりに入力: \" £ @ # ~ € ¬",
        exportButton: "Ubuntu 用に書き出す…",
        exportCaption: "keyd をインストールし、このキーボードを Linux でも同じ設定にするスクリプトを保存します。",
        passwordNote: "単純なキーの入れ替えはパスワード欄でも有効です。記号、テキスト、ショートカットは無効です。"
    )

    static let ko = KeyActionStrings(
        layerNormal: "누를 때",
        layerShift: "Shift와 함께",
        layerAltGr: "Alt Gr와 함께",
        kindUnchanged: "변경 없음",
        kindKey: "키",
        kindText: "텍스트 입력",
        kindShortcut: "단축키",
        kindOpen: "열기",
        kindRun: "명령 실행",
        macCommandPlaceholder: "Mac 명령",
        linuxCommandPlaceholder: "Linux 명령 (선택)",
        textPlaceholder: "입력할 텍스트",
        openPlaceholder: "앱, 파일 또는 URL",
        chooseButton: "선택…",
        spareCountFormat: "사용자 키: %d / %d 사용 중",
        overflowWarning: "일부 키는 빈 자리가 없어 일반 키로 동작합니다.",
        needsAccessibility: "기호, 텍스트, 단축키에는 손쉬운 사용 권한이 필요합니다. 그 전까지 해당 키는 일반 키로 동작합니다.",
        presetUK: "인쇄된 영국식 기호로 맞추기",
        presetCaption: "Shift와 Alt Gr로 키캡에 적힌 대로 입력: \" £ @ # ~ € ¬",
        exportButton: "Ubuntu용으로 내보내기…",
        exportCaption: "keyd를 설치하고 Linux에서 이 키보드를 똑같이 설정하는 스크립트를 저장합니다.",
        passwordNote: "단순한 키 교체는 암호 입력란에서도 작동합니다. 기호, 텍스트, 단축키는 작동하지 않습니다."
    )

    static let zhHans = KeyActionStrings(
        layerNormal: "按下",
        layerShift: "加 Shift",
        layerAltGr: "加 Alt Gr",
        kindUnchanged: "不变",
        kindKey: "按键",
        kindText: "输入文本",
        kindShortcut: "快捷键",
        kindOpen: "打开",
        kindRun: "运行命令",
        macCommandPlaceholder: "Mac 命令",
        linuxCommandPlaceholder: "Linux 命令（可选）",
        textPlaceholder: "要输入的文本",
        openPlaceholder: "应用、文件或 URL",
        chooseButton: "选择…",
        spareCountFormat: "自定义按键：已用 %d / %d",
        overflowWarning: "部分按键没有空位，按普通按键工作。",
        needsAccessibility: "符号、文本和快捷键需要辅助功能权限。在此之前这些按键按普通按键工作。",
        presetUK: "按键帽印的英式符号",
        presetCaption: "Shift 和 Alt Gr 输入键帽上印的字符：\" £ @ # ~ € ¬",
        exportButton: "导出到 Ubuntu…",
        exportCaption: "保存一个脚本，安装 keyd 并在 Linux 上把这个键盘设成一样。",
        passwordNote: "简单的按键交换在密码框中也有效。符号、文本和快捷键无效。"
    )

    static let zhTW = KeyActionStrings(
        layerNormal: "按下",
        layerShift: "加 Shift",
        layerAltGr: "加 Alt Gr",
        kindUnchanged: "不變",
        kindKey: "按鍵",
        kindText: "輸入文字",
        kindShortcut: "快速鍵",
        kindOpen: "打開",
        kindRun: "執行指令",
        macCommandPlaceholder: "Mac 指令",
        linuxCommandPlaceholder: "Linux 指令（選填）",
        textPlaceholder: "要輸入的文字",
        openPlaceholder: "App、檔案或 URL",
        chooseButton: "選擇…",
        spareCountFormat: "自訂按鍵：已用 %d / %d",
        overflowWarning: "部分按鍵沒有空位，以一般按鍵運作。",
        needsAccessibility: "符號、文字和快速鍵需要輔助使用權限。在此之前這些按鍵以一般按鍵運作。",
        presetUK: "依鍵帽印的英式符號",
        presetCaption: "Shift 和 Alt Gr 輸入鍵帽上印的字元：\" £ @ # ~ € ¬",
        exportButton: "匯出到 Ubuntu…",
        exportCaption: "儲存一個腳本，安裝 keyd 並在 Linux 上把這個鍵盤設成一樣。",
        passwordNote: "簡單的按鍵交換在密碼欄位中也有效。符號、文字和快速鍵無效。"
    )

    static let zhHK = KeyActionStrings(
        layerNormal: "按下",
        layerShift: "加 Shift",
        layerAltGr: "加 Alt Gr",
        kindUnchanged: "不變",
        kindKey: "按鍵",
        kindText: "輸入文字",
        kindShortcut: "快捷鍵",
        kindOpen: "開啟",
        kindRun: "執行指令",
        macCommandPlaceholder: "Mac 指令",
        linuxCommandPlaceholder: "Linux 指令（選填）",
        textPlaceholder: "要輸入的文字",
        openPlaceholder: "App、檔案或 URL",
        chooseButton: "選擇…",
        spareCountFormat: "自訂按鍵：已用 %d / %d",
        overflowWarning: "部分按鍵沒有空位，以一般按鍵運作。",
        needsAccessibility: "符號、文字和快捷鍵需要輔助使用權限。在此之前這些按鍵以一般按鍵運作。",
        presetUK: "依鍵帽印的英式符號",
        presetCaption: "Shift 和 Alt Gr 輸入鍵帽上印的字元：\" £ @ # ~ € ¬",
        exportButton: "匯出到 Ubuntu…",
        exportCaption: "儲存一個腳本，安裝 keyd 並在 Linux 上把這個鍵盤設成一樣。",
        passwordNote: "簡單的按鍵交換在密碼欄位中也有效。符號、文字和快捷鍵無效。"
    )
}
