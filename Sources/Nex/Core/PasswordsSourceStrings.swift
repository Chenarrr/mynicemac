import Foundation

/// Strings for choosing where passwords come from.
struct PasswordsSourceStrings {
    let sourceLabel: String
    let sourceBitwarden: String
    let sourceBitwardenEU: String
    let sourceSelfHosted: String
    let sourceOnePassword: String
    let sourceApple: String
    let onePasswordCaption: String
    let onePasswordMissing: String
    let onePasswordUnlock: String
    let appleCaption: String
    let openApplePasswords: String
}

extension FeatureStrings {
    static func passwordsSource(_ language: AppLanguage) -> PasswordsSourceStrings {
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

extension PasswordsSourceStrings {
    static let enUS = PasswordsSourceStrings(
        sourceLabel: "Source",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (EU)",
        sourceSelfHosted: "Own server (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Apple Passwords",
        onePasswordCaption: "Uses the 1Password app. In 1Password, turn on Settings › Developer › Integrate with 1Password CLI; each use is approved there with Touch ID.",
        onePasswordMissing: "1Password CLI is not installed. Install it with: brew install 1password-cli",
        onePasswordUnlock: "Unlock with 1Password",
        appleCaption: "Apple does not let other apps read its Passwords app, so the shortcut opens it; its own AutoFill fills the fields.",
        openApplePasswords: "Open Passwords"
    )

    static let ptBR = PasswordsSourceStrings(
        sourceLabel: "Origem",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (UE)",
        sourceSelfHosted: "Servidor próprio (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Senhas da Apple",
        onePasswordCaption: "Usa o app 1Password. No 1Password, ative Ajustes › Desenvolvedor › Integrar com o 1Password CLI; cada uso é aprovado lá com o Touch ID.",
        onePasswordMissing: "O 1Password CLI não está instalado. Instale com: brew install 1password-cli",
        onePasswordUnlock: "Desbloquear com o 1Password",
        appleCaption: "A Apple não deixa outros apps lerem o app Senhas, então o atalho o abre; o próprio Preenchimento Automático dele preenche os campos.",
        openApplePasswords: "Abrir Senhas"
    )

    static let tr = PasswordsSourceStrings(
        sourceLabel: "Kaynak",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (AB)",
        sourceSelfHosted: "Kendi sunucun (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Apple Parolalar",
        onePasswordCaption: "1Password uygulamasını kullanır. 1Password’da Ayarlar › Geliştirici › 1Password CLI ile Entegre Et’i aç; her kullanım orada Touch ID ile onaylanır.",
        onePasswordMissing: "1Password CLI kurulu değil. Şununla kur: brew install 1password-cli",
        onePasswordUnlock: "1Password ile kilidi aç",
        appleCaption: "Apple, Parolalar uygulamasını başka uygulamaların okumasına izin vermez; kısayol onu açar, kendi Otomatik Doldurma’sı alanları doldurur.",
        openApplePasswords: "Parolalar’ı aç"
    )

    static let ru = PasswordsSourceStrings(
        sourceLabel: "Источник",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (ЕС)",
        sourceSelfHosted: "Свой сервер (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Пароли Apple",
        onePasswordCaption: "Использует приложение 1Password. В 1Password включите Настройки › Разработчик › Интеграция с 1Password CLI; каждое использование подтверждается там через Touch ID.",
        onePasswordMissing: "1Password CLI не установлен. Установите: brew install 1password-cli",
        onePasswordUnlock: "Разблокировать через 1Password",
        appleCaption: "Apple не даёт другим приложениям читать «Пароли», поэтому сочетание открывает их; поля заполняет их собственное автозаполнение.",
        openApplePasswords: "Открыть «Пароли»"
    )

    static let es = PasswordsSourceStrings(
        sourceLabel: "Origen",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (UE)",
        sourceSelfHosted: "Servidor propio (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Contraseñas de Apple",
        onePasswordCaption: "Usa la app 1Password. En 1Password, activa Ajustes › Desarrollador › Integrar con 1Password CLI; cada uso se aprueba allí con Touch ID.",
        onePasswordMissing: "1Password CLI no está instalado. Instálalo con: brew install 1password-cli",
        onePasswordUnlock: "Desbloquear con 1Password",
        appleCaption: "Apple no deja que otras apps lean su app Contraseñas, así que el atajo la abre; su propio Autorrelleno rellena los campos.",
        openApplePasswords: "Abrir Contraseñas"
    )

    static let de = PasswordsSourceStrings(
        sourceLabel: "Quelle",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (EU)",
        sourceSelfHosted: "Eigener Server (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Apple Passwörter",
        onePasswordCaption: "Nutzt die 1Password-App. Schalte in 1Password Einstellungen › Entwickler › Mit 1Password CLI integrieren ein; jede Nutzung wird dort mit Touch ID bestätigt.",
        onePasswordMissing: "1Password CLI ist nicht installiert. Installiere es mit: brew install 1password-cli",
        onePasswordUnlock: "Mit 1Password entsperren",
        appleCaption: "Apple lässt andere Apps die Passwörter-App nicht lesen, daher öffnet der Kurzbefehl sie; ihr eigenes automatisches Ausfüllen füllt die Felder.",
        openApplePasswords: "Passwörter öffnen"
    )

    static let fr = PasswordsSourceStrings(
        sourceLabel: "Source",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (UE)",
        sourceSelfHosted: "Serveur personnel (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Mots de passe Apple",
        onePasswordCaption: "Utilise l’app 1Password. Dans 1Password, activez Réglages › Développeur › Intégrer avec 1Password CLI ; chaque usage y est approuvé avec Touch ID.",
        onePasswordMissing: "1Password CLI n’est pas installé. Installez-le avec : brew install 1password-cli",
        onePasswordUnlock: "Déverrouiller avec 1Password",
        appleCaption: "Apple ne laisse pas les autres apps lire son app Mots de passe, le raccourci l’ouvre donc ; son propre remplissage automatique remplit les champs.",
        openApplePasswords: "Ouvrir Mots de passe"
    )

    static let it = PasswordsSourceStrings(
        sourceLabel: "Origine",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (UE)",
        sourceSelfHosted: "Server personale (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Password di Apple",
        onePasswordCaption: "Usa l’app 1Password. In 1Password attiva Impostazioni › Sviluppatore › Integra con 1Password CLI; ogni uso viene approvato lì con Touch ID.",
        onePasswordMissing: "1Password CLI non è installato. Installalo con: brew install 1password-cli",
        onePasswordUnlock: "Sblocca con 1Password",
        appleCaption: "Apple non lascia che altre app leggano l’app Password, quindi la scorciatoia la apre; il suo riempimento automatico compila i campi.",
        openApplePasswords: "Apri Password"
    )

    static let ja = PasswordsSourceStrings(
        sourceLabel: "ソース",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (EU)",
        sourceSelfHosted: "自分のサーバ (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Apple パスワード",
        onePasswordCaption: "1Password アプリを使います。1Password の 設定 › 開発者 › 1Password CLI と連携 をオンにしてください。使うたびに Touch ID で承認します。",
        onePasswordMissing: "1Password CLI がインストールされていません。インストール: brew install 1password-cli",
        onePasswordUnlock: "1Password でロック解除",
        appleCaption: "Apple はパスワード App を他の App から読めないようにしているため、ショートカットでそれを開きます。入力は App 自身の自動入力が行います。",
        openApplePasswords: "パスワードを開く"
    )

    static let ko = PasswordsSourceStrings(
        sourceLabel: "소스",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden (EU)",
        sourceSelfHosted: "자체 서버 (Vaultwarden)",
        sourceOnePassword: "1Password",
        sourceApple: "Apple 암호",
        onePasswordCaption: "1Password 앱을 사용합니다. 1Password에서 설정 › 개발자 › 1Password CLI와 통합을 켜세요. 사용할 때마다 Touch ID로 승인합니다.",
        onePasswordMissing: "1Password CLI가 설치되어 있지 않습니다. 설치: brew install 1password-cli",
        onePasswordUnlock: "1Password로 잠금 해제",
        appleCaption: "Apple은 다른 앱이 암호 앱을 읽지 못하게 하므로 단축키로 그 앱을 엽니다. 입력은 암호 앱의 자동 완성이 합니다.",
        openApplePasswords: "암호 열기"
    )

    static let zhHans = PasswordsSourceStrings(
        sourceLabel: "来源",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden（欧盟）",
        sourceSelfHosted: "自建服务器（Vaultwarden）",
        sourceOnePassword: "1Password",
        sourceApple: "Apple 密码",
        onePasswordCaption: "使用 1Password app。在 1Password 中打开 设置 › 开发者 › 与 1Password CLI 集成；每次使用都在那里用触控 ID 批准。",
        onePasswordMissing: "未安装 1Password CLI。安装：brew install 1password-cli",
        onePasswordUnlock: "用 1Password 解锁",
        appleCaption: "Apple 不允许其他 app 读取“密码”app，所以快捷键会打开它；由它自己的自动填充来填写。",
        openApplePasswords: "打开“密码”"
    )

    static let zhTW = PasswordsSourceStrings(
        sourceLabel: "來源",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden（歐盟）",
        sourceSelfHosted: "自架伺服器（Vaultwarden）",
        sourceOnePassword: "1Password",
        sourceApple: "Apple 密碼",
        onePasswordCaption: "使用 1Password App。在 1Password 中開啟 設定 › 開發者 › 與 1Password CLI 整合；每次使用都在那裡以 Touch ID 核准。",
        onePasswordMissing: "尚未安裝 1Password CLI。安裝：brew install 1password-cli",
        onePasswordUnlock: "用 1Password 解鎖",
        appleCaption: "Apple 不允許其他 App 讀取「密碼」App，因此快速鍵會打開它；由它自己的自動填寫來填入。",
        openApplePasswords: "打開「密碼」"
    )

    static let zhHK = PasswordsSourceStrings(
        sourceLabel: "來源",
        sourceBitwarden: "Bitwarden",
        sourceBitwardenEU: "Bitwarden（歐盟）",
        sourceSelfHosted: "自建伺服器（Vaultwarden）",
        sourceOnePassword: "1Password",
        sourceApple: "Apple 密碼",
        onePasswordCaption: "使用 1Password App。在 1Password 中開啟 設定 › 開發者 › 與 1Password CLI 整合；每次使用都在那裡以 Touch ID 批准。",
        onePasswordMissing: "尚未安裝 1Password CLI。安裝：brew install 1password-cli",
        onePasswordUnlock: "用 1Password 解鎖",
        appleCaption: "Apple 不容許其他 App 讀取「密碼」App，因此快捷鍵會打開它；由它自己的自動填寫來填入。",
        openApplePasswords: "打開「密碼」"
    )

}
