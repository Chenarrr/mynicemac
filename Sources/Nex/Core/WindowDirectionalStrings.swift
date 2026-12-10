
struct WindowDirectionalStrings {
    let title: String
    let caption: String

    static func localized(_ language: AppLanguage) -> WindowDirectionalStrings {
        switch language {
        case .enUS: return .init(title: "Shortcut + pointer layout", caption: "Hold the shortcut, move the pointer toward an edge or corner, then let go to place the front window.")
        case .ptBR: return .init(title: "Atalho + ponteiro", caption: "Segure o atalho, leve o ponteiro a uma borda ou canto e solte para encaixar a janela da frente.")
        case .tr: return .init(title: "Kestirme + işaretçi düzeni", caption: "Kısayolu tut, imleci bir kenara ya da köşeye götür ve öndeki pencereyi yerleştirmek için bırak.")
        case .ru: return .init(title: "Сочетание + указатель", caption: "Держите сочетание, ведите указатель к краю или углу и отпустите, чтобы поставить переднее окно.")
        case .es: return .init(title: "Atajo + puntero", caption: "Mantén el atajo, lleva el puntero a un borde o esquina y suelta para colocar la ventana de delante.")
        case .de: return .init(title: "Kürzel + Zeiger", caption: "Kürzel halten, Zeiger an einen Rand oder in eine Ecke führen und loslassen, um das vordere Fenster zu platzieren.")
        case .fr: return .init(title: "Raccourci + pointeur", caption: "Maintenez le raccourci, menez le pointeur vers un bord ou un coin, puis lâchez pour placer la fenêtre au premier plan.")
        case .it: return .init(title: "Scorciatoia + puntatore", caption: "Tieni la scorciatoia, porta il puntatore a un bordo o a un angolo e lascia per sistemare la finestra in primo piano.")
        case .ja: return .init(title: "ショートカット＋ポインタ配置", caption: "ショートカットを押したままポインタを端または角へ動かし、放すとアクティブウインドウを配置します。")
        case .ko: return .init(title: "단축키 + 포인터 배치", caption: "단축키를 누른 채 포인터를 가장자리나 모서리로 가져간 뒤 놓으면 맨 앞 윈도우가 그 자리에 놓입니다.")
        case .zhHans: return .init(title: "快捷键 + 鼠标布局", caption: "按住快捷键，将鼠标移向屏幕边缘或角落，松开后摆放当前窗口。")
        case .zhTW: return .init(title: "快速鍵 + 滑鼠配置", caption: "按住快速鍵，將滑鼠移向螢幕邊緣或角落，放開後配置目前視窗。")
        case .zhHK: return .init(title: "快捷鍵 + 滑鼠配置", caption: "按住快捷鍵，將滑鼠移向螢幕邊緣或角落，放開後配置目前視窗。")
        }
    }
}
