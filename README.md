# my-org-dashboard

GUI Emacs にミニバッファなしの専用 fullscreen Frame を作り、上段に大きな時計、下段に当日分の Org Agenda を表示する小さな dashboard です。

## Features

- 専用 Frame は mode line、header line、tab line、scroll bar などを非表示にします。
- Dashboard Frame 自体はミニバッファを持たず、必要なときだけ起動元 Frame のミニバッファを代理利用します。
- 時計は既定で毎秒更新されます。
- Agenda は既定で当日 1 日分を表示し、定期更新できます。
- 時計領域の操作案内は既定で表示しません。

## Requirements

- Emacs 27.1 以上
- Org 9.3 以上
- GUI Emacs

## Installation

このリポジトリを load-path に追加して読み込みます。

```elisp
(add-to-list 'load-path "/path/to/my-org-dashboard")
(require 'my-org-dashboard)
```

必要なら起動用のキーを割り当てます。

```elisp
(global-set-key (kbd "C-c d") #'my-org-dashboard-open)
```

Org Agenda の対象ファイルは通常どおり `org-agenda-files` で設定します。

```elisp
(setq org-agenda-files '("~/org/agenda.org" "~/org/tasks.org"))
```

## Usage

Dashboard を開きます。

```text
M-x my-org-dashboard-open
```

読み込まれているバージョンとファイルを確認します。

```text
M-x my-org-dashboard-show-version
```

状態を診断します。

```text
M-x my-org-dashboard-diagnose
```

## Key Bindings

時計ペインでは次のキーが使えます。

| Key | Action |
| --- | --- |
| `q` | Dashboard Frame を閉じる |
| `g` | 時計と Agenda を更新する |
| `TAB`, `RET`, `o` | Agenda ペインへ移動する |

Agenda ペインでは次のキーが使えます。

| Key | Action |
| --- | --- |
| `q` | Dashboard Frame を閉じる |
| `g` | 時計と Agenda を更新する |
| `S-TAB` | 時計ペインへ移動する |

## Customization

主な設定項目です。

| Variable | Default | Description |
| --- | --- | --- |
| `my-org-dashboard-top-height-ratio` | `0.35` | 上段の高さの割合 |
| `my-org-dashboard-minimum-pane-height` | `8` | 上段・下段それぞれの最小行数 |
| `my-org-dashboard-date-format` | `"%Y年%m月%d日"` | 日付の `format-time-string` 形式 |
| `my-org-dashboard-weekday-names` | 日本語曜日名 | 曜日名。`nil` なら非表示 |
| `my-org-dashboard-time-format` | `"%H:%M:%S"` | 時計の `format-time-string` 形式 |
| `my-org-dashboard-clock-update-interval` | `1` | 時計の更新間隔秒 |
| `my-org-dashboard-agenda-update-interval` | `10` | Agenda の自動更新間隔秒。`nil` なら無効 |
| `my-org-dashboard-agenda-header` | `"今日の予定"` | 標準 Agenda の見出し。`nil` なら Org 標準 |
| `my-org-dashboard-agenda-command-key` | `nil` | `org-agenda-custom-commands` のキー。`nil` なら当日 1 日分 |
| `my-org-dashboard-help-text` | `nil` | 時計領域の操作案内。文字列を入れると表示 |
| `my-org-dashboard-frame-parameters` | fullscreen frame 設定 | 専用 Frame に渡す frame parameter |

例:

```elisp
(setq my-org-dashboard-top-height-ratio 0.4
      my-org-dashboard-time-format "%H:%M"
      my-org-dashboard-agenda-update-interval nil
      my-org-dashboard-help-text nil)
```

Face は `M-x customize-group RET my-org-dashboard RET` から調整できます。

- `my-org-dashboard-clock-face`
- `my-org-dashboard-date-face`
- `my-org-dashboard-help-face`

## Notes

- Dashboard は GUI Emacs 専用です。ターミナル Emacs では起動できません。
- `my-org-dashboard-agenda-command-key` に文字列を設定すると、対応する `org-agenda-custom-commands` を下段に表示します。
- `q` は Agenda 本来の終了ではなく、Dashboard Frame 全体を閉じる操作として扱われます。
