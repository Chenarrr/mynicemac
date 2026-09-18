import Foundation

struct KeyRemapStrings {
    let pageTitle: String
    let hubDescription: String
    let enable: String
    let enableCaption: String
    let deviceLabel: String
    let fromLabel: String
    let toLabel: String
    let addButton: String
    let removeButton: String
    let noRules: String
    let disabledOption: String
    let foreignFailure: String
    let systemFailure: String
    let noDevices: String
    let testTitle: String
    let testCaption: String
    let testIdle: String
    let rulesFor: String
}

extension FeatureStrings {
    static func keyRemap(_ language: AppLanguage) -> KeyRemapStrings {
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

extension KeyRemapStrings {
    static let enUS = KeyRemapStrings(
        pageTitle: "Key remapping",
        hubDescription: "Send one key as another, per keyboard, through the system’s own mapping table.",
        enable: "Change keys",
        enableCaption: "Rules apply while Nex runs and are lifted when it quits. They hold in password fields too.",
        deviceLabel: "Keyboard",
        fromLabel: "Key",
        toLabel: "Sends",
        addButton: "Add",
        removeButton: "Remove",
        noRules: "No keys changed yet.",
        disabledOption: "Nothing, key off",
        foreignFailure: "Another app already maps that key on this keyboard.",
        systemFailure: "macOS refused the change.",
        noDevices: "No keyboard found.",
        testTitle: "Test it",
        testCaption: "Press any key with this window in front. What Nex sees appears here.",
        testIdle: "Press a key",
        rulesFor: "Rules"
    )

    static let ptBR = KeyRemapStrings(
        pageTitle: "Remapeamento de teclas",
        hubDescription: "Envie uma tecla como outra, por teclado, pela tabela de mapeamento do próprio sistema.",
        enable: "Trocar teclas",
        enableCaption: "As regras valem enquanto o Nex roda e saem quando ele é encerrado. Também valem em campos de senha.",
        deviceLabel: "Teclado",
        fromLabel: "Tecla",
        toLabel: "Envia",
        addButton: "Adicionar",
        removeButton: "Remover",
        noRules: "Nenhuma tecla trocada ainda.",
        disabledOption: "Nada, tecla desligada",
        foreignFailure: "Outro app já mapeia essa tecla neste teclado.",
        systemFailure: "O macOS recusou a mudança.",
        noDevices: "Nenhum teclado encontrado.",
        testTitle: "Testar",
        testCaption: "Pressione uma tecla com esta janela à frente. O que o Nex recebe aparece aqui.",
        testIdle: "Pressione uma tecla",
        rulesFor: "Regras"
    )

    static let tr = KeyRemapStrings(
        pageTitle: "Tuş değiştirme",
        hubDescription: "Bir tuşu başka bir tuş olarak gönder, klavye başına, sistemin kendi eşleme tablosuyla.",
        enable: "Tuşları değiştir",
        enableCaption: "Kurallar Nex çalışırken geçerlidir ve çıkınca kalkar. Parola alanlarında da geçerlidir.",
        deviceLabel: "Klavye",
        fromLabel: "Tuş",
        toLabel: "Gönderir",
        addButton: "Ekle",
        removeButton: "Kaldır",
        noRules: "Henüz değişen tuş yok.",
        disabledOption: "Hiçbir şey, tuş kapalı",
        foreignFailure: "Bu klavyede o tuşu başka bir uygulama eşliyor.",
        systemFailure: "macOS değişikliği reddetti.",
        noDevices: "Klavye bulunamadı.",
        testTitle: "Dene",
        testCaption: "Bu pencere öndeyken bir tuşa bas. Nex’in gördüğü burada görünür.",
        testIdle: "Bir tuşa bas",
        rulesFor: "Kurallar"
    )

    static let ru = KeyRemapStrings(
        pageTitle: "Переназначение клавиш",
        hubDescription: "Одна клавиша отправляет другую, для каждой клавиатуры, через системную таблицу сопоставления.",
        enable: "Менять клавиши",
        enableCaption: "Правила действуют, пока работает Nex, и снимаются при выходе. В полях пароля тоже.",
        deviceLabel: "Клавиатура",
        fromLabel: "Клавиша",
        toLabel: "Отправляет",
        addButton: "Добавить",
        removeButton: "Удалить",
        noRules: "Пока ни одна клавиша не изменена.",
        disabledOption: "Ничего, клавиша выключена",
        foreignFailure: "Эту клавишу на этой клавиатуре уже занимает другое приложение.",
        systemFailure: "macOS отклонила изменение.",
        noDevices: "Клавиатура не найдена.",
        testTitle: "Проверка",
        testCaption: "Нажмите любую клавишу, когда это окно впереди. Здесь появится то, что получил Nex.",
        testIdle: "Нажмите клавишу",
        rulesFor: "Правила"
    )

    static let es = KeyRemapStrings(
        pageTitle: "Reasignación de teclas",
        hubDescription: "Envía una tecla como otra, por teclado, a través de la tabla de asignación del propio sistema.",
        enable: "Cambiar teclas",
        enableCaption: "Las reglas valen mientras Nex esté abierto y se retiran al salir. También valen en campos de contraseña.",
        deviceLabel: "Teclado",
        fromLabel: "Tecla",
        toLabel: "Envía",
        addButton: "Añadir",
        removeButton: "Quitar",
        noRules: "Ninguna tecla cambiada todavía.",
        disabledOption: "Nada, tecla apagada",
        foreignFailure: "Otra app ya asigna esa tecla en este teclado.",
        systemFailure: "macOS rechazó el cambio.",
        noDevices: "No se encontró ningún teclado.",
        testTitle: "Probar",
        testCaption: "Pulsa una tecla con esta ventana delante. Lo que Nex recibe aparece aquí.",
        testIdle: "Pulsa una tecla",
        rulesFor: "Reglas"
    )

    static let de = KeyRemapStrings(
        pageTitle: "Tastenbelegung",
        hubDescription: "Eine Taste als andere senden, pro Tastatur, über die Zuordnungstabelle des Systems.",
        enable: "Tasten ändern",
        enableCaption: "Regeln gelten, solange Nex läuft, und werden beim Beenden aufgehoben. Auch in Passwortfeldern.",
        deviceLabel: "Tastatur",
        fromLabel: "Taste",
        toLabel: "Sendet",
        addButton: "Hinzufügen",
        removeButton: "Entfernen",
        noRules: "Noch keine Taste geändert.",
        disabledOption: "Nichts, Taste aus",
        foreignFailure: "Eine andere App belegt diese Taste auf dieser Tastatur bereits.",
        systemFailure: "macOS hat die Änderung abgelehnt.",
        noDevices: "Keine Tastatur gefunden.",
        testTitle: "Testen",
        testCaption: "Drücke eine Taste, während dieses Fenster vorn ist. Was Nex bekommt, steht hier.",
        testIdle: "Taste drücken",
        rulesFor: "Regeln"
    )

    static let fr = KeyRemapStrings(
        pageTitle: "Réattribution des touches",
        hubDescription: "Envoyer une touche comme une autre, clavier par clavier, via la table de correspondance du système.",
        enable: "Changer les touches",
        enableCaption: "Les règles valent tant que Nex tourne et sont levées à la fermeture. Dans les champs de mot de passe aussi.",
        deviceLabel: "Clavier",
        fromLabel: "Touche",
        toLabel: "Envoie",
        addButton: "Ajouter",
        removeButton: "Retirer",
        noRules: "Aucune touche changée pour l’instant.",
        disabledOption: "Rien, touche coupée",
        foreignFailure: "Une autre app occupe déjà cette touche sur ce clavier.",
        systemFailure: "macOS a refusé la modification.",
        noDevices: "Aucun clavier trouvé.",
        testTitle: "Tester",
        testCaption: "Appuyez sur une touche avec cette fenêtre au premier plan. Ce que Nex reçoit s’affiche ici.",
        testIdle: "Appuyez sur une touche",
        rulesFor: "Règles"
    )

    static let it = KeyRemapStrings(
        pageTitle: "Rimappatura tasti",
        hubDescription: "Invia un tasto come un altro, per tastiera, tramite la tabella di mappatura del sistema.",
        enable: "Cambia tasti",
        enableCaption: "Le regole valgono finché Nex è in funzione e cadono alla chiusura. Anche nei campi password.",
        deviceLabel: "Tastiera",
        fromLabel: "Tasto",
        toLabel: "Invia",
        addButton: "Aggiungi",
        removeButton: "Rimuovi",
        noRules: "Nessun tasto cambiato finora.",
        disabledOption: "Niente, tasto spento",
        foreignFailure: "Un’altra app occupa già quel tasto su questa tastiera.",
        systemFailure: "macOS ha rifiutato la modifica.",
        noDevices: "Nessuna tastiera trovata.",
        testTitle: "Prova",
        testCaption: "Premi un tasto con questa finestra in primo piano. Qui compare ciò che riceve Nex.",
        testIdle: "Premi un tasto",
        rulesFor: "Regole"
    )

    static let ja = KeyRemapStrings(
        pageTitle: "キーの割り当て変更",
        hubDescription: "キーボードごとに、あるキーを別のキーとして送ります。システム自身のマッピング表を使います。",
        enable: "キーを変更",
        enableCaption: "ルールはNexの実行中だけ有効で、終了すると解除されます。パスワード欄でも効きます。",
        deviceLabel: "キーボード",
        fromLabel: "キー",
        toLabel: "送るキー",
        addButton: "追加",
        removeButton: "削除",
        noRules: "まだ変更したキーはありません。",
        disabledOption: "なし（キーを無効）",
        foreignFailure: "このキーボードのそのキーは、ほかのアプリがすでに割り当てています。",
        systemFailure: "macOSが変更を拒否しました。",
        noDevices: "キーボードが見つかりません。",
        testTitle: "テスト",
        testCaption: "このウインドウを前面にしてキーを押してください。Nexが受け取ったキーがここに出ます。",
        testIdle: "キーを押してください",
        rulesFor: "ルール"
    )

    static let ko = KeyRemapStrings(
        pageTitle: "키 재지정",
        hubDescription: "키보드별로 한 키를 다른 키로 보냅니다. 시스템 자체의 매핑 표를 사용합니다.",
        enable: "키 바꾸기",
        enableCaption: "규칙은 Nex가 실행되는 동안만 적용되고 종료하면 해제됩니다. 암호 입력란에서도 작동합니다.",
        deviceLabel: "키보드",
        fromLabel: "키",
        toLabel: "보낼 키",
        addButton: "추가",
        removeButton: "제거",
        noRules: "아직 바꾼 키가 없습니다.",
        disabledOption: "없음, 키 끄기",
        foreignFailure: "이 키보드의 해당 키는 다른 앱이 이미 사용 중입니다.",
        systemFailure: "macOS가 변경을 거부했습니다.",
        noDevices: "키보드를 찾을 수 없습니다.",
        testTitle: "테스트",
        testCaption: "이 창이 앞에 있는 상태에서 아무 키나 누르세요. Nex가 받은 키가 여기에 나옵니다.",
        testIdle: "키를 누르세요",
        rulesFor: "규칙"
    )

    static let zhHans = KeyRemapStrings(
        pageTitle: "按键重映射",
        hubDescription: "按键盘逐一把一个键发送为另一个键，走系统自带的映射表。",
        enable: "更改按键",
        enableCaption: "规则在 Nex 运行期间有效，退出后解除。在密码输入框中同样有效。",
        deviceLabel: "键盘",
        fromLabel: "按键",
        toLabel: "发送为",
        addButton: "添加",
        removeButton: "移除",
        noRules: "还没有更改任何按键。",
        disabledOption: "无，关闭该键",
        foreignFailure: "此键盘上的该键已被其他 App 占用。",
        systemFailure: "macOS 拒绝了此更改。",
        noDevices: "未找到键盘。",
        testTitle: "测试",
        testCaption: "让此窗口在前面，按任意键。Nex 收到的键会显示在这里。",
        testIdle: "按一个键",
        rulesFor: "规则"
    )

    static let zhTW = KeyRemapStrings(
        pageTitle: "按鍵重新對應",
        hubDescription: "依鍵盤把一個鍵送出為另一個鍵，使用系統內建的對應表。",
        enable: "更改按鍵",
        enableCaption: "規則在 Nex 執行期間有效，結束後解除。在密碼欄位中同樣有效。",
        deviceLabel: "鍵盤",
        fromLabel: "按鍵",
        toLabel: "送出為",
        addButton: "加入",
        removeButton: "移除",
        noRules: "尚未更改任何按鍵。",
        disabledOption: "無，關閉此鍵",
        foreignFailure: "此鍵盤上的該鍵已被其他 App 佔用。",
        systemFailure: "macOS 拒絕了這項更改。",
        noDevices: "找不到鍵盤。",
        testTitle: "測試",
        testCaption: "讓此視窗在前面，按任意鍵。Nex 收到的鍵會顯示在這裡。",
        testIdle: "按一個鍵",
        rulesFor: "規則"
    )

    static let zhHK = KeyRemapStrings(
        pageTitle: "按鍵重新對應",
        hubDescription: "按鍵盤將一個鍵送出為另一個鍵，用系統內置嘅對應表。",
        enable: "更改按鍵",
        enableCaption: "規則喺 Nex 行緊嘅時候有效，結束後解除。喺密碼欄位都有效。",
        deviceLabel: "鍵盤",
        fromLabel: "按鍵",
        toLabel: "送出為",
        addButton: "加入",
        removeButton: "移除",
        noRules: "仲未更改過任何按鍵。",
        disabledOption: "無，關閉呢個鍵",
        foreignFailure: "呢個鍵盤上嘅該鍵已經俾其他 App 佔用。",
        systemFailure: "macOS 拒絕咗呢項更改。",
        noDevices: "搵唔到鍵盤。",
        testTitle: "測試",
        testCaption: "等呢個視窗喺前面，撳任何鍵。Nex 收到嘅鍵會喺呢度顯示。",
        testIdle: "撳一個鍵",
        rulesFor: "規則"
    )
}
