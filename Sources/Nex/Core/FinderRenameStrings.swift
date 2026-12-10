
import Foundation

struct FinderRenameFeatureStrings {
    let pageTitle: String
    let hubTitle: String
    let hubDescription: String
    let enableLabel: String
    let caption: String
    let shortcutLabel: String
}

extension FeatureStrings {
    static func finderRename(_ language: AppLanguage) -> FinderRenameFeatureStrings {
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

extension FinderRenameFeatureStrings {
    static let enUS = FinderRenameFeatureStrings(
        pageTitle: "Finder shortcuts",
        hubTitle: "Rename shortcut",
        hubDescription: "Rename the selected file or folder with a shortcut of your choice.",
        enableLabel: "Use a shortcut to rename",
        caption: "Works only in Finder and never in text fields. F2 counts as a normal key; if yours sets brightness, press Fn-F2 or pick a different shortcut.",
        shortcutLabel: "Rename"
    )

    static let ptBR = FinderRenameFeatureStrings(
        pageTitle: "Atalhos do Finder",
        hubTitle: "Atalho para renomear",
        hubDescription: "Renomeie o arquivo ou pasta selecionado com um atalho seu.",
        enableLabel: "Usar um atalho para renomear",
        caption: "Só age no Finder e nunca em campos de texto. F2 conta como tecla normal; se a sua muda o brilho, use Fn-F2 ou outro atalho.",
        shortcutLabel: "Renomear"
    )

    static let tr = FinderRenameFeatureStrings(
        pageTitle: "Finder kısayolları",
        hubTitle: "Yeniden adlandırma kısayolu",
        hubDescription: "Seçili dosya ya da klasörü kendi kısayolunla yeniden adlandır.",
        enableLabel: "Yeniden adlandırmak için kısayol kullan",
        caption: "Yalnızca Finder’da çalışır, metin alanlarında asla. F2 normal tuş sayılır; seninki parlaklığı ayarlıyorsa Fn-F2 ya da başka bir kısayol kullan.",
        shortcutLabel: "Yeniden adlandır"
    )

    static let ru = FinderRenameFeatureStrings(
        pageTitle: "Сочетания Finder",
        hubTitle: "Сочетание для переименования",
        hubDescription: "Переименуйте выбранный файл или папку своим сочетанием.",
        enableLabel: "Использовать сочетание для переименования",
        caption: "Работает только в Finder, никогда в текстовых полях. F2 считается обычной клавишей; если ваша меняет яркость, жмите Fn-F2 или выберите другое сочетание.",
        shortcutLabel: "Переименовать"
    )

    static let es = FinderRenameFeatureStrings(
        pageTitle: "Atajos del Finder",
        hubTitle: "Atajo para renombrar",
        hubDescription: "Renombra el archivo o carpeta elegido con un atajo tuyo.",
        enableLabel: "Usar un atajo para renombrar",
        caption: "Solo actúa en el Finder y nunca en campos de texto. F2 cuenta como tecla normal; si la tuya cambia el brillo, usa Fn-F2 u otro atajo.",
        shortcutLabel: "Renombrar"
    )

    static let de = FinderRenameFeatureStrings(
        pageTitle: "Finder-Kurzbefehle",
        hubTitle: "Kurzbefehl zum Umbenennen",
        hubDescription: "Benenne die gewählte Datei oder den Ordner mit einem eigenen Kurzbefehl um.",
        enableLabel: "Mit einem Kurzbefehl umbenennen",
        caption: "Wirkt nur im Finder und nie in Textfeldern. F2 zählt als normale Taste; regelt deine die Helligkeit, nimm Fn-F2 oder einen anderen Kurzbefehl.",
        shortcutLabel: "Umbenennen"
    )

    static let fr = FinderRenameFeatureStrings(
        pageTitle: "Raccourcis du Finder",
        hubTitle: "Raccourci pour renommer",
        hubDescription: "Renommez le fichier ou dossier sélectionné avec un raccourci à vous.",
        enableLabel: "Utiliser un raccourci pour renommer",
        caption: "N’agit que dans le Finder, jamais dans les champs de texte. F2 compte comme une touche normale. Si la vôtre règle la luminosité, utilisez Fn-F2 ou un autre raccourci.",
        shortcutLabel: "Renommer"
    )

    static let it = FinderRenameFeatureStrings(
        pageTitle: "Abbreviazioni del Finder",
        hubTitle: "Abbreviazione per rinominare",
        hubDescription: "Rinomina il file o la cartella scelta con un’abbreviazione tua.",
        enableLabel: "Usa un’abbreviazione per rinominare",
        caption: "Agisce solo nel Finder e mai nei campi di testo. F2 conta come tasto normale; se il tuo regola la luminosità, usa Fn-F2 o un’altra abbreviazione.",
        shortcutLabel: "Rinomina"
    )

    static let ja = FinderRenameFeatureStrings(
        pageTitle: "Finderのショートカット",
        hubTitle: "名前変更のショートカット",
        hubDescription: "選択したファイルやフォルダを、選んだショートカットで名前変更します。",
        enableLabel: "ショートカットで名前を変更",
        caption: "ショートカットはFinderでのみ動作し、テキスト欄には影響しません。F2は通常のキーとして動作します。明るさを調整する場合はFn-F2を使うか、別のショートカットを選んでください。",
        shortcutLabel: "名前を変更"
    )

    static let ko = FinderRenameFeatureStrings(
        pageTitle: "Finder 단축키",
        hubTitle: "이름 변경 단축키",
        hubDescription: "고른 파일이나 폴더 이름을 내 단축키로 바꿉니다.",
        enableLabel: "단축키로 이름 변경",
        caption: "Finder에서만 작동하고 텍스트 필드에서는 절대 작동하지 않습니다. F2는 일반 키로 칩니다. 밝기 키라면 Fn-F2나 다른 단축키를 쓰세요.",
        shortcutLabel: "이름 변경"
    )

    static let zhHans = FinderRenameFeatureStrings(
        pageTitle: "访达快捷键",
        hubTitle: "重命名快捷键",
        hubDescription: "使用你选择的快捷键重命名所选文件或文件夹。",
        enableLabel: "使用快捷键重命名",
        caption: "只在访达里生效，绝不在文本框里生效。F2 当普通键用；如果你的 F2 调亮度，就按 Fn-F2 或换个快捷键。",
        shortcutLabel: "重命名"
    )

    static let zhTW = FinderRenameFeatureStrings(
        pageTitle: "Finder 快捷鍵",
        hubTitle: "重新命名快捷鍵",
        hubDescription: "使用你選擇的快捷鍵重新命名所選檔案或資料夾。",
        enableLabel: "使用快捷鍵重新命名",
        caption: "只在 Finder 裡生效，絕不在文字框裡生效。F2 當普通鍵用；如果你的 F2 調亮度，就按 Fn-F2 或換個快速鍵。",
        shortcutLabel: "重新命名"
    )

    static let zhHK = FinderRenameFeatureStrings(
        pageTitle: "Finder 快捷鍵",
        hubTitle: "重新命名快捷鍵",
        hubDescription: "使用你選擇的快捷鍵重新命名所選檔案或資料夾。",
        enableLabel: "使用快捷鍵重新命名",
        caption: "只在 Finder 裏生效，絕不在文本框裏生效。F2 當普通鍵用；如果你的 F2 調亮度，就按 Fn-F2 或換個快捷鍵。",
        shortcutLabel: "重新命名"
    )
}
