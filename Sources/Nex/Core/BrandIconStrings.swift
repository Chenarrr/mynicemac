import Foundation

/// The two icon choices: what sits in the menu bar and what the Dock shows.
struct BrandIconStrings {
    let menuBarIconLabel: String
    let mark: String
    let slashOnly: String
    let outline: String
    let dot: String
    let letter: String
    let tintToggle: String
    let appIconLabel: String
    let appIconDefault: String
    let appIconLight: String
    let appIconMono: String
    let appIconTinted: String
    let appIconCaption: String
}

extension FeatureStrings {
    static func brandIcons(_ language: AppLanguage) -> BrandIconStrings {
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

extension BrandIconStrings {
    static let enUS = BrandIconStrings(
        menuBarIconLabel: "Menu bar icon",
        mark: "Nex mark",
        slashOnly: "Slash only",
        outline: "Outline",
        dot: "Dot",
        letter: "N",
        tintToggle: "Tint the icon with the accent colour",
        appIconLabel: "App icon",
        appIconDefault: "Default",
        appIconLight: "Light",
        appIconMono: "Mono",
        appIconTinted: "Accent",
        appIconCaption: "Shows in the Dock and the app switcher. The Finder keeps the bundled icon."
    )

    static let ptBR = BrandIconStrings(
        menuBarIconLabel: "Ícone da barra de menus",
        mark: "Marca Nex",
        slashOnly: "Só a barra",
        outline: "Contorno",
        dot: "Ponto",
        letter: "N",
        tintToggle: "Tingir o ícone com a cor de destaque",
        appIconLabel: "Ícone do app",
        appIconDefault: "Padrão",
        appIconLight: "Claro",
        appIconMono: "Mono",
        appIconTinted: "Destaque",
        appIconCaption: "Aparece no Dock e no seletor de apps. O Finder mantém o ícone do pacote."
    )

    static let tr = BrandIconStrings(
        menuBarIconLabel: "Menü çubuğu simgesi",
        mark: "Nex işareti",
        slashOnly: "Sadece çizgi",
        outline: "Dış çizgi",
        dot: "Nokta",
        letter: "N",
        tintToggle: "Simgeyi vurgu rengiyle boya",
        appIconLabel: "Uygulama simgesi",
        appIconDefault: "Varsayılan",
        appIconLight: "Açık",
        appIconMono: "Tek renk",
        appIconTinted: "Vurgu",
        appIconCaption: "Dock’ta ve uygulama değiştiricide görünür. Finder paketteki simgeyi korur."
    )

    static let ru = BrandIconStrings(
        menuBarIconLabel: "Значок в строке меню",
        mark: "Знак Nex",
        slashOnly: "Только штрих",
        outline: "Контур",
        dot: "Точка",
        letter: "N",
        tintToggle: "Окрасить значок акцентным цветом",
        appIconLabel: "Значок приложения",
        appIconDefault: "Стандартный",
        appIconLight: "Светлый",
        appIconMono: "Моно",
        appIconTinted: "Акцент",
        appIconCaption: "Виден в Dock и переключателе приложений. Finder оставляет значок из пакета."
    )

    static let es = BrandIconStrings(
        menuBarIconLabel: "Icono de la barra de menús",
        mark: "Marca Nex",
        slashOnly: "Solo la barra",
        outline: "Contorno",
        dot: "Punto",
        letter: "N",
        tintToggle: "Teñir el icono con el color de acento",
        appIconLabel: "Icono de la app",
        appIconDefault: "Predeterminado",
        appIconLight: "Claro",
        appIconMono: "Mono",
        appIconTinted: "Acento",
        appIconCaption: "Se ve en el Dock y en el selector de apps. El Finder conserva el icono del paquete."
    )

    static let de = BrandIconStrings(
        menuBarIconLabel: "Menüleistensymbol",
        mark: "Nex-Zeichen",
        slashOnly: "Nur Schrägstrich",
        outline: "Kontur",
        dot: "Punkt",
        letter: "N",
        tintToggle: "Symbol in der Akzentfarbe einfärben",
        appIconLabel: "App-Symbol",
        appIconDefault: "Standard",
        appIconLight: "Hell",
        appIconMono: "Mono",
        appIconTinted: "Akzent",
        appIconCaption: "Erscheint im Dock und im App-Umschalter. Der Finder behält das Symbol des Pakets."
    )

    static let fr = BrandIconStrings(
        menuBarIconLabel: "Icône de la barre des menus",
        mark: "Marque Nex",
        slashOnly: "Barre seule",
        outline: "Contour",
        dot: "Point",
        letter: "N",
        tintToggle: "Teinter l’icône avec la couleur d’accent",
        appIconLabel: "Icône de l’app",
        appIconDefault: "Par défaut",
        appIconLight: "Clair",
        appIconMono: "Mono",
        appIconTinted: "Accent",
        appIconCaption: "Visible dans le Dock et le sélecteur d’apps. Le Finder garde l’icône du paquet."
    )

    static let it = BrandIconStrings(
        menuBarIconLabel: "Icona della barra dei menu",
        mark: "Marchio Nex",
        slashOnly: "Solo la barra",
        outline: "Contorno",
        dot: "Punto",
        letter: "N",
        tintToggle: "Colora l’icona con il colore d’accento",
        appIconLabel: "Icona dell’app",
        appIconDefault: "Predefinita",
        appIconLight: "Chiara",
        appIconMono: "Mono",
        appIconTinted: "Accento",
        appIconCaption: "Compare nel Dock e nel selettore di app. Il Finder mantiene l’icona del pacchetto."
    )

    static let ja = BrandIconStrings(
        menuBarIconLabel: "メニューバーのアイコン",
        mark: "Nex マーク",
        slashOnly: "スラッシュのみ",
        outline: "アウトライン",
        dot: "ドット",
        letter: "N",
        tintToggle: "アイコンをアクセントカラーで着色",
        appIconLabel: "アプリアイコン",
        appIconDefault: "標準",
        appIconLight: "ライト",
        appIconMono: "モノ",
        appIconTinted: "アクセント",
        appIconCaption: "Dockとアプリスイッチャーに表示されます。Finderはバンドルのアイコンのままです。"
    )

    static let ko = BrandIconStrings(
        menuBarIconLabel: "메뉴 막대 아이콘",
        mark: "Nex 마크",
        slashOnly: "슬래시만",
        outline: "외곽선",
        dot: "점",
        letter: "N",
        tintToggle: "아이콘을 강조 색상으로 칠하기",
        appIconLabel: "앱 아이콘",
        appIconDefault: "기본",
        appIconLight: "라이트",
        appIconMono: "모노",
        appIconTinted: "강조",
        appIconCaption: "Dock과 앱 전환기에 표시됩니다. Finder는 번들 아이콘을 유지합니다."
    )

    static let zhHans = BrandIconStrings(
        menuBarIconLabel: "菜单栏图标",
        mark: "Nex 标志",
        slashOnly: "仅斜线",
        outline: "轮廓",
        dot: "圆点",
        letter: "N",
        tintToggle: "用强调色为图标着色",
        appIconLabel: "App 图标",
        appIconDefault: "默认",
        appIconLight: "浅色",
        appIconMono: "单色",
        appIconTinted: "强调色",
        appIconCaption: "显示在程序坞和 App 切换器中。访达仍使用捆绑包中的图标。"
    )

    static let zhTW = BrandIconStrings(
        menuBarIconLabel: "選單列圖示",
        mark: "Nex 標誌",
        slashOnly: "僅斜線",
        outline: "外框",
        dot: "圓點",
        letter: "N",
        tintToggle: "以強調色為圖示上色",
        appIconLabel: "App 圖示",
        appIconDefault: "預設",
        appIconLight: "淺色",
        appIconMono: "單色",
        appIconTinted: "強調色",
        appIconCaption: "顯示在 Dock 與 App 切換器中。Finder 仍使用套件內的圖示。"
    )

    static let zhHK = BrandIconStrings(
        menuBarIconLabel: "選單列圖示",
        mark: "Nex 標誌",
        slashOnly: "只有斜線",
        outline: "外框",
        dot: "圓點",
        letter: "N",
        tintToggle: "用強調色為圖示上色",
        appIconLabel: "App 圖示",
        appIconDefault: "預設",
        appIconLight: "淺色",
        appIconMono: "單色",
        appIconTinted: "強調色",
        appIconCaption: "喺 Dock 同 App 切換器顯示。Finder 仍然用套件裏面嘅圖示。"
    )
}
