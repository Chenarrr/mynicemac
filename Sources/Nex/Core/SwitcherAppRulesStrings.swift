
import Foundation

struct SwitcherAppRulesStrings {
    let listTitle: String
    let addButton: String
    let removeButton: String
    let behaviorLabel: String
    let showWithoutWindows: String
    let windowsOnly: String
    let hidden: String
    let caption: String
}

extension FeatureStrings {
    static func switcherAppRules(_ language: AppLanguage) -> SwitcherAppRulesStrings {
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

extension SwitcherAppRulesStrings {
    static let enUS = SwitcherAppRulesStrings(
        listTitle: "Rules by app",
        addButton: "Add an app…",
        removeButton: "Remove",
        behaviorLabel: "Switcher behavior",
        showWithoutWindows: "Show without windows",
        windowsOnly: "Windows only",
        hidden: "Never show",
        caption: "Set how each app shows up. Apps with no rule follow the choice above."
    )

    static let ptBR = SwitcherAppRulesStrings(
        listTitle: "Regras por app",
        addButton: "Adicionar app…",
        removeButton: "Remover",
        behaviorLabel: "Comportamento no alternador",
        showWithoutWindows: "Mostrar sem janelas",
        windowsOnly: "Só com janelas",
        hidden: "Nunca mostrar",
        caption: "Defina como cada app aparece. Apps sem regra seguem a opção acima."
    )

    static let tr = SwitcherAppRulesStrings(
        listTitle: "Uygulamaya göre kurallar",
        addButton: "Uygulama ekle…",
        removeButton: "Kaldır",
        behaviorLabel: "Değiştirici davranışı",
        showWithoutWindows: "Pencere olmadan göster",
        windowsOnly: "Yalnızca pencereler",
        hidden: "Asla gösterme",
        caption: "Her uygulamanın nasıl görüneceğini belirle. Kuralı olmayanlar yukarıdaki seçimi izler."
    )

    static let ru = SwitcherAppRulesStrings(
        listTitle: "Правила для приложений",
        addButton: "Добавить приложение…",
        removeButton: "Удалить",
        behaviorLabel: "Поведение в переключателе",
        showWithoutWindows: "Показывать без окон",
        windowsOnly: "Только с окнами",
        hidden: "Никогда не показывать",
        caption: "Решите, как показывается каждое приложение. Без правила работает выбор выше."
    )

    static let es = SwitcherAppRulesStrings(
        listTitle: "Reglas por app",
        addButton: "Añadir app…",
        removeButton: "Quitar",
        behaviorLabel: "Comportamiento en el selector",
        showWithoutWindows: "Mostrar sin ventanas",
        windowsOnly: "Solo con ventanas",
        hidden: "No mostrar nunca",
        caption: "Decide cómo se muestra cada app. Las que no tienen regla siguen la opción de arriba."
    )

    static let de = SwitcherAppRulesStrings(
        listTitle: "Regeln pro App",
        addButton: "App hinzufügen…",
        removeButton: "Entfernen",
        behaviorLabel: "Verhalten im Umschalter",
        showWithoutWindows: "Ohne Fenster anzeigen",
        windowsOnly: "Nur mit Fenstern",
        hidden: "Nie anzeigen",
        caption: "Leg fest, wie jede App auftaucht. Apps ohne Regel folgen der Wahl oben."
    )

    static let fr = SwitcherAppRulesStrings(
        listTitle: "Règles par app",
        addButton: "Ajouter une app…",
        removeButton: "Retirer",
        behaviorLabel: "Comportement dans le sélecteur",
        showWithoutWindows: "Afficher sans fenêtre",
        windowsOnly: "Avec fenêtres uniquement",
        hidden: "Ne jamais afficher",
        caption: "Décidez comment chaque app s’affiche. Les apps sans règle suivent le choix du dessus."
    )

    static let it = SwitcherAppRulesStrings(
        listTitle: "Regole per app",
        addButton: "Aggiungi app…",
        removeButton: "Rimuovi",
        behaviorLabel: "Comportamento nel selettore",
        showWithoutWindows: "Mostra senza finestre",
        windowsOnly: "Solo con finestre",
        hidden: "Non mostrare mai",
        caption: "Decidi come si mostra ogni app. Le app senza regola seguono la scelta sopra."
    )

    static let ja = SwitcherAppRulesStrings(
        listTitle: "Appごとのルール",
        addButton: "Appを追加…",
        removeButton: "削除",
        behaviorLabel: "スイッチャーでの表示",
        showWithoutWindows: "ウインドウなしでも表示",
        windowsOnly: "ウインドウがある時のみ",
        hidden: "常に非表示",
        caption: "Appごとの表示方法を選びます。ルールのないAppには上の設定が使われます。"
    )

    static let ko = SwitcherAppRulesStrings(
        listTitle: "앱별 규칙",
        addButton: "앱 추가…",
        removeButton: "제거",
        behaviorLabel: "전환기 표시 방식",
        showWithoutWindows: "창 없이도 표시",
        windowsOnly: "창이 있을 때만",
        hidden: "항상 숨기기",
        caption: "앱마다 어떻게 보일지 정하세요. 규칙 없는 앱은 위 선택을 따릅니다."
    )

    static let zhHans = SwitcherAppRulesStrings(
        listTitle: "按 App 设置规则",
        addButton: "添加 App…",
        removeButton: "移除",
        behaviorLabel: "切换器显示方式",
        showWithoutWindows: "无窗口时也显示",
        windowsOnly: "仅有窗口时显示",
        hidden: "始终不显示",
        caption: "决定每个 App 怎么显示。没规则的 App 跟随上面的选项。"
    )

    static let zhTW = SwitcherAppRulesStrings(
        listTitle: "各 App 規則",
        addButton: "加入 App…",
        removeButton: "移除",
        behaviorLabel: "切換器顯示方式",
        showWithoutWindows: "沒有視窗時也顯示",
        windowsOnly: "僅有視窗時顯示",
        hidden: "一律不顯示",
        caption: "決定每個 App 怎麼顯示。沒規則的 App 跟隨上面的選項。"
    )

    static let zhHK = SwitcherAppRulesStrings(
        listTitle: "各 App 規則",
        addButton: "加入 App…",
        removeButton: "移除",
        behaviorLabel: "切換器顯示方式",
        showWithoutWindows: "沒有視窗時也顯示",
        windowsOnly: "僅有視窗時顯示",
        hidden: "一律不顯示",
        caption: "決定每個 App 怎麼顯示。沒規則的 App 跟隨上面的選項。"
    )
}
