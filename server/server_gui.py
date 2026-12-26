"""FreeMyFinance 云同步服务端桌面控制台（shadcn/ui Zinc 风格）.

零额外第三方依赖（纯标准库 tkinter），专为 Windows Server 2022 公网直连设计：
- 极简 Zinc 黑白灰 1px 描边卡片、胶囊分段 Tab、状态 Badge、高对比扁平按钮
- 一键启动 / 停止 / 重启后端服务，实时健康检查 JSON 预览
- 应用版本发布（直接写入 /api/v1/app/update 国内直连更新接口，仅几百字节 JSON）
- 用户列表（仅元数据，账本全程 AES-256-GCM 加密）与实时滚动终端日志
"""

from __future__ import annotations

import datetime as dt
import json
import os
import re
import ssl
import subprocess
import sys
import threading
import time
import tkinter as tk
import urllib.request
from pathlib import Path
from tkinter import filedialog, messagebox, scrolledtext, ttk

BASE_DIR = Path(__file__).resolve().parent
if str(BASE_DIR) not in sys.path:
    sys.path.insert(0, str(BASE_DIR))

import app as sync_app  # noqa: E402
import ssl_manager  # noqa: E402

# shadcn/ui Zinc light palette
BG = "#FAFAFA"
CARD = "#FFFFFF"
MUTED_BG = "#F4F4F5"
BORDER = "#E4E4E7"
FG = "#09090B"
MUTED_FG = "#71717A"
PRIMARY = "#18181B"
PRIMARY_HOVER = "#27272A"
PRIMARY_FG = "#FAFAFA"
DANGER = "#DC2626"
DANGER_BG = "#FEF2F2"
DANGER_BORDER = "#FECACA"
OK = "#10B981"
OK_BG = "#ECFDF5"
OK_FG = "#047857"
OK_BORDER = "#A7F3D0"
WARN = "#D97706"
WARN_BG = "#FFFBEB"
WARN_BORDER = "#FDE68A"

FONT_UI = "Microsoft YaHei UI"
FONT_MONO = "Consolas"


def _fmt_bytes(b: int) -> str:
    if b <= 0:
        return "0 B"
    if b < 1024:
        return f"{b} B"
    if b < 1024 * 1024:
        return f"{b / 1024:.1f} KB"
    return f"{b / (1024 * 1024):.2f} MB"


def _fmt_ts(ts: int | None) -> str:
    if not ts:
        return "从未"
    return dt.datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M:%S")


class ShadcnButton(tk.Label):
    """Flat 1px-bordered button mimicking shadcn/ui Button variants."""

    def __init__(
        self,
        parent: tk.Widget,
        text: str,
        command,
        variant: str = "outline",
        padx: int = 14,
        pady: int = 7,
        font_size: int = 9,
    ) -> None:
        self._command = command
        self._variant = variant
        self._disabled = False

        if variant == "primary":
            self._bg, self._hover, self._fg, self._bd = PRIMARY, PRIMARY_HOVER, PRIMARY_FG, PRIMARY
        elif variant == "secondary":
            self._bg, self._hover, self._fg, self._bd = MUTED_BG, "#E4E4E7", FG, MUTED_BG
        elif variant == "destructive":
            self._bg, self._hover, self._fg, self._bd = DANGER_BG, "#FEE2E2", DANGER, DANGER_BORDER
        else:  # outline
            self._bg, self._hover, self._fg, self._bd = CARD, MUTED_BG, FG, BORDER

        super().__init__(
            parent,
            text=text,
            font=(FONT_UI, font_size, "bold" if variant == "primary" else "normal"),
            bg=self._bg,
            fg=self._fg,
            padx=padx,
            pady=pady,
            cursor="hand2",
            highlightthickness=1,
            highlightbackground=self._bd,
            highlightcolor=self._bd,
        )
        self.bind("<Enter>", self._on_enter)
        self.bind("<Leave>", self._on_leave)
        self.bind("<Button-1>", self._on_click)

    def _on_enter(self, _e=None) -> None:
        if not self._disabled:
            self.configure(bg=self._hover)

    def _on_leave(self, _e=None) -> None:
        if not self._disabled:
            self.configure(bg=self._bg)

    def _on_click(self, _e=None) -> None:
        if not self._disabled and self._command:
            self._command()

    def set_disabled(self, disabled: bool) -> None:
        self._disabled = disabled
        if disabled:
            self.configure(bg=MUTED_BG, fg="#A1A1AA", highlightbackground=BORDER, cursor="arrow")
        else:
            self.configure(bg=self._bg, fg=self._fg, highlightbackground=self._bd, cursor="hand2")

    def set_text(self, text: str) -> None:
        self.configure(text=text)


def _card(parent: tk.Widget, padx: int = 16, pady: int = 14) -> tk.Frame:
    return tk.Frame(
        parent,
        bg=CARD,
        highlightthickness=1,
        highlightbackground=BORDER,
        highlightcolor=BORDER,
        padx=padx,
        pady=pady,
    )


def _entry(parent: tk.Widget, width: int = 20) -> tk.Entry:
    return tk.Entry(
        parent,
        width=width,
        font=(FONT_UI, 9),
        bg=CARD,
        fg=FG,
        insertbackground=FG,
        relief=tk.FLAT,
        highlightthickness=1,
        highlightbackground=BORDER,
        highlightcolor=FG,
    )


class ServerGuiApp(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("FreeMyFinance Sync Server")
        self.geometry("1000x760")
        self.minsize(860, 660)
        self.configure(bg=BG)

        self.settings = sync_app.get_settings()
        self.proc: subprocess.Popen[str] | None = None
        self._closing = False
        self._last_log_text = ""
        self._active_tab = "overview"

        self._configure_ttk_table()
        self._build_layout()
        self._load_app_update_fields()
        self._load_shared_ai_fields()
        self._refresh_ssl_status()
        self._refresh_status()
        self._refresh_users()
        self._refresh_logs()

        self.protocol("WM_DELETE_WINDOW", self._on_close)
        self.after(2000, self._poll_tick)
        self._start_ssl_auto_renew_loop()

    def _configure_ttk_table(self) -> None:
        style = ttk.Style(self)
        try:
            style.theme_use("clam")
        except tk.TclError:
            pass
        style.configure(
            "Shadcn.Treeview",
            background=CARD,
            foreground=FG,
            fieldbackground=CARD,
            borderwidth=0,
            rowheight=34,
            font=(FONT_UI, 9),
        )
        style.configure(
            "Shadcn.Treeview.Heading",
            background=BG,
            foreground=MUTED_FG,
            borderwidth=0,
            relief=tk.FLAT,
            font=(FONT_UI, 9, "bold"),
            padding=(8, 8),
        )
        style.map(
            "Shadcn.Treeview",
            background=[("selected", MUTED_BG)],
            foreground=[("selected", FG)],
        )

    def _build_layout(self) -> None:
        root = tk.Frame(self, bg=BG)
        root.pack(fill=tk.BOTH, expand=True, padx=22, pady=18)

        # --- Header ---
        header = tk.Frame(root, bg=BG)
        header.pack(fill=tk.X, pady=(0, 14))

        h_left = tk.Frame(header, bg=BG)
        h_left.pack(side=tk.LEFT, fill=tk.X, expand=True)

        title_row = tk.Frame(h_left, bg=BG)
        title_row.pack(anchor="w")

        logo = tk.Label(
            title_row,
            text="¥",
            font=(FONT_UI, 11, "bold"),
            bg=PRIMARY,
            fg=PRIMARY_FG,
            width=3,
            height=1,
            pady=4,
        )
        logo.pack(side=tk.LEFT, padx=(0, 10))

        tk.Label(
            title_row,
            text="FreeMyFinance Sync Server",
            font=(FONT_UI, 15, "bold"),
            bg=BG,
            fg=FG,
        ).pack(side=tk.LEFT)

        self.status_badge = tk.Label(
            title_row,
            text="● 已停止",
            font=(FONT_UI, 8, "bold"),
            bg=MUTED_BG,
            fg=MUTED_FG,
            padx=10,
            pady=3,
            highlightthickness=1,
            highlightbackground=BORDER,
        )
        self.status_badge.pack(side=tk.LEFT, padx=(12, 0))

        self.sub_label = tk.Label(
            h_left,
            text=f"监听 {self.settings.host}:{self.settings.port} · 纯 JSON 接口（无 Web 后台）· GZip 已启用",
            font=(FONT_UI, 9),
            bg=BG,
            fg=MUTED_FG,
        )
        self.sub_label.pack(anchor="w", pady=(5, 0))

        h_right = tk.Frame(header, bg=BG)
        h_right.pack(side=tk.RIGHT, anchor="center")

        self.btn_start = ShadcnButton(h_right, "启动服务", self.start_server, variant="primary")
        self.btn_start.pack(side=tk.LEFT, padx=(0, 6))
        self.btn_stop = ShadcnButton(h_right, "停止", self.stop_server, variant="destructive")
        self.btn_stop.pack(side=tk.LEFT, padx=(0, 6))
        self.btn_restart = ShadcnButton(h_right, "重启", self.restart_server, variant="outline")
        self.btn_restart.pack(side=tk.LEFT)

        # --- KPI Row (4 clean hairline cards) ---
        kpi_row = tk.Frame(root, bg=BG)
        kpi_row.pack(fill=tk.X, pady=(0, 14))
        for i in range(4):
            kpi_row.columnconfigure(i, weight=1, uniform="kpi")

        self.var_users = tk.StringVar(value="-")
        self.var_snaps = tk.StringVar(value="-")
        self.var_dbsize = tk.StringVar(value="-")
        self.var_uptime = tk.StringVar(value="未运行")

        kpi_defs = [
            ("注册用户", self.var_users, "账户总数"),
            ("加密快照", self.var_snaps, "AES-256-GCM 密文"),
            ("数据库占用", self.var_dbsize, "含 WAL 事务日志"),
            ("运行状态", self.var_uptime, "uptime / 注册开关"),
        ]
        for idx, (label, var, hint) in enumerate(kpi_defs):
            c = _card(kpi_row, padx=16, pady=12)
            c.grid(row=0, column=idx, sticky="nsew", padx=(0 if idx == 0 else 10, 0))
            tk.Label(c, text=label, font=(FONT_UI, 9), bg=CARD, fg=MUTED_FG).pack(anchor="w")
            tk.Label(c, textvariable=var, font=(FONT_UI, 16, "bold"), bg=CARD, fg=FG).pack(anchor="w", pady=(4, 2))
            tk.Label(c, text=hint, font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG).pack(anchor="w")

        # --- Segmented Tabs (shadcn TabsList style) ---
        tabs_wrap = tk.Frame(root, bg=BG)
        tabs_wrap.pack(fill=tk.X, pady=(0, 12))

        self.tabs_bar = tk.Frame(
            tabs_wrap,
            bg=MUTED_BG,
            padx=4,
            pady=4,
            highlightthickness=1,
            highlightbackground=BORDER,
        )
        self.tabs_bar.pack(side=tk.LEFT)

        self._tab_buttons: dict[str, tk.Label] = {}
        for key, label in [
            ("overview", "概览与版本发布"),
            ("ai", "共享 AI 额度"),
            ("rates", "每日汇率"),
            ("cards", "卡面库"),
            ("users", "用户管理"),
            ("logs", "运行日志"),
        ]:
            lbl = tk.Label(
                self.tabs_bar,
                text=label,
                font=(FONT_UI, 9, "bold"),
                padx=16,
                pady=6,
                cursor="hand2",
            )
            lbl.pack(side=tk.LEFT, padx=2)
            lbl.bind("<Button-1>", lambda _e, k=key: self._switch_tab(k))
            self._tab_buttons[key] = lbl

        # Quick refresh on right side of tabs row
        right_tools = tk.Frame(tabs_wrap, bg=BG)
        right_tools.pack(side=tk.RIGHT)
        ShadcnButton(right_tools, "打开 .env", self.open_env_file, variant="outline", padx=11, pady=5, font_size=8).pack(side=tk.LEFT, padx=(0, 6))
        ShadcnButton(right_tools, "数据目录", self.open_data_dir, variant="outline", padx=11, pady=5, font_size=8).pack(side=tk.LEFT, padx=(0, 6))
        ShadcnButton(right_tools, "刷新全部", self._refresh_all, variant="secondary", padx=11, pady=5, font_size=8).pack(side=tk.LEFT)

        # --- Tab Content Container ---
        self.body = tk.Frame(root, bg=BG)
        self.body.pack(fill=tk.BOTH, expand=True)

        self.tab_frames: dict[str, tk.Frame] = {
            "overview": tk.Frame(self.body, bg=BG),
            "ai": tk.Frame(self.body, bg=BG),
            "rates": tk.Frame(self.body, bg=BG),
            "cards": tk.Frame(self.body, bg=BG),
            "users": tk.Frame(self.body, bg=BG),
            "logs": tk.Frame(self.body, bg=BG),
        }

        self._build_overview_tab(self.tab_frames["overview"])
        self._build_ai_tab(self.tab_frames["ai"])
        self._build_rates_tab(self.tab_frames["rates"])
        self._build_cards_tab(self.tab_frames["cards"])
        self._build_users_tab(self.tab_frames["users"])
        self._build_logs_tab(self.tab_frames["logs"])
        self._switch_tab("overview")

    def _switch_tab(self, key: str) -> None:
        self._active_tab = key
        for k, f in self.tab_frames.items():
            f.pack_forget()
            btn = self._tab_buttons[k]
            if k == key:
                btn.configure(bg=CARD, fg=FG, highlightthickness=1, highlightbackground=BORDER)
            else:
                btn.configure(bg=MUTED_BG, fg=MUTED_FG, highlightthickness=0)
        self.tab_frames[key].pack(fill=tk.BOTH, expand=True)

    def _build_overview_tab(self, parent: tk.Frame) -> None:
        canvas = tk.Canvas(parent, bg=BG, highlightthickness=0, bd=0)
        scrollbar = ttk.Scrollbar(parent, orient="vertical", command=canvas.yview)
        inner = tk.Frame(canvas, bg=BG)
        window_id = canvas.create_window((0, 0), window=inner, anchor="nw")
        canvas.configure(yscrollcommand=scrollbar.set)

        scrollbar.pack(side=tk.RIGHT, fill=tk.Y)
        canvas.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)

        def _sync_scrollregion(_event=None) -> None:
            canvas.configure(scrollregion=canvas.bbox("all"))

        def _sync_width(event) -> None:
            canvas.itemconfigure(window_id, width=event.width)

        def _on_mousewheel(event) -> None:
            if self._active_tab != "overview":
                return
            widget = event.widget
            # Let multi-line Text widgets scroll themselves when hovered
            if isinstance(widget, tk.Text):
                return
            canvas.yview_scroll(int(-1 * (event.delta / 120)), "units")

        inner.bind("<Configure>", _sync_scrollregion)
        canvas.bind("<Configure>", _sync_width)
        canvas.bind_all("<MouseWheel>", _on_mousewheel)

        # Card 1: App Update Publisher
        upd = _card(inner, padx=18, pady=16)
        upd.pack(fill=tk.X, pady=(0, 12))

        tk.Label(upd, text="应用版本发布", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        tk.Label(
            upd,
            text="直接写入 /api/v1/app/update（仅约 200 字节 JSON，无需访问 GitHub）。切换「测试版」可仅向标记为测试用户的登录账号推送更新。",
            font=(FONT_UI, 8),
            bg=CARD,
            fg=MUTED_FG,
        ).pack(anchor="w", pady=(2, 8))

        chan_bar = tk.Frame(upd, bg=CARD)
        chan_bar.pack(fill=tk.X, pady=(0, 8))
        self.var_upd_channel = tk.StringVar(value="stable")
        tk.Radiobutton(
            chan_bar,
            text="正式版（全量用户）",
            variable=self.var_upd_channel,
            value="stable",
            command=self._load_app_update_fields,
            bg=CARD,
            fg=FG,
            activebackground=CARD,
            selectcolor=CARD,
            font=(FONT_UI, 9),
        ).pack(side=tk.LEFT, padx=(0, 14))
        tk.Radiobutton(
            chan_bar,
            text="测试版（仅测试用户）",
            variable=self.var_upd_channel,
            value="beta",
            command=self._load_app_update_fields,
            bg=CARD,
            fg=FG,
            activebackground=CARD,
            selectcolor=CARD,
            font=(FONT_UI, 9),
        ).pack(side=tk.LEFT)
        self.beta_status_badge = tk.Label(
            chan_bar,
            text="● 测试版未开启",
            font=(FONT_UI, 8, "bold"),
            bg=MUTED_BG,
            fg=MUTED_FG,
            padx=9,
            pady=2,
            highlightthickness=1,
            highlightbackground=BORDER,
        )
        self.beta_status_badge.pack(side=tk.RIGHT)

        grid = tk.Frame(upd, bg=CARD)
        grid.pack(fill=tk.X)
        grid.columnconfigure(1, weight=1)

        tk.Label(grid, text="最新版本号", font=(FONT_UI, 9), bg=CARD, fg=FG, width=11, anchor="w").grid(row=0, column=0, pady=4, sticky="w")
        row_ver = tk.Frame(grid, bg=CARD)
        row_ver.grid(row=0, column=1, pady=4, sticky="ew")
        self.ent_upd_ver = _entry(row_ver, width=14)
        self.ent_upd_ver.pack(side=tk.LEFT, ipady=4)

        tk.Label(row_ver, text="APK 外链直链", font=(FONT_UI, 9), bg=CARD, fg=FG).pack(side=tk.LEFT, padx=(18, 8))
        self.ent_upd_url = _entry(row_ver, width=40)
        self.ent_upd_url.pack(side=tk.LEFT, fill=tk.X, expand=True, ipady=4)

        tk.Label(grid, text="更新说明", font=(FONT_UI, 9), bg=CARD, fg=FG, width=11, anchor="w").grid(row=1, column=0, pady=(8, 4), sticky="nw")
        self.txt_upd_notes = tk.Text(
            grid,
            height=4,
            font=(FONT_UI, 9),
            bg=CARD,
            fg=FG,
            insertbackground=FG,
            relief=tk.FLAT,
            highlightthickness=1,
            highlightbackground=BORDER,
            highlightcolor=FG,
            padx=8,
            pady=6,
        )
        self.txt_upd_notes.grid(row=1, column=1, pady=(8, 4), sticky="ew")

        upd_foot = tk.Frame(upd, bg=CARD)
        upd_foot.pack(fill=tk.X, pady=(10, 0))
        self.var_upd_force = tk.BooleanVar(value=False)
        tk.Checkbutton(
            upd_foot,
            text="强制更新",
            variable=self.var_upd_force,
            bg=CARD,
            fg=FG,
            activebackground=CARD,
            selectcolor=CARD,
            font=(FONT_UI, 9),
        ).pack(side=tk.LEFT)
        ShadcnButton(upd_foot, "保存并发布版本", self.save_app_update, variant="primary", padx=16, pady=6).pack(side=tk.RIGHT)
        ShadcnButton(upd_foot, "停用测试版", self.disable_beta_update, variant="outline", padx=12, pady=6).pack(side=tk.RIGHT, padx=(0, 8))

        # Bottom split: Ops + Health JSON
        bottom = tk.Frame(inner, bg=BG)
        bottom.pack(fill=tk.BOTH, expand=True)
        bottom.columnconfigure(0, weight=1, uniform="bot")
        bottom.columnconfigure(1, weight=1, uniform="bot")
        bottom.rowconfigure(0, weight=1)

        # Card 2: Quick Ops
        ops = _card(bottom, padx=18, pady=16)
        ops.grid(row=0, column=0, sticky="nsew", padx=(0, 6))

        tk.Label(ops, text="快捷运维", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        tk.Label(ops, text="注册管控、SQLite 热备份与 SMTP 发信测试", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG).pack(anchor="w", pady=(2, 12))

        btn_row = tk.Frame(ops, bg=CARD)
        btn_row.pack(fill=tk.X, pady=(0, 12))
        self.btn_toggle_reg = ShadcnButton(btn_row, "暂停新用户注册", self.toggle_registration, variant="outline")
        self.btn_toggle_reg.pack(side=tk.LEFT, padx=(0, 8))
        ShadcnButton(btn_row, "立即热备份数据库", self.trigger_backup, variant="secondary").pack(side=tk.LEFT)

        tk.Frame(ops, bg=BORDER, height=1).pack(fill=tk.X, pady=(0, 10))

        tk.Label(ops, text="WebDAV 异地备份（WEBDAV_BACKUP）", font=(FONT_UI, 9, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        self.lbl_webdav_status = tk.Label(ops, text="加载中...", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG)
        self.lbl_webdav_status.pack(anchor="w", pady=(2, 8))
        wd_row = tk.Frame(ops, bg=CARD)
        wd_row.pack(fill=tk.X, pady=(0, 12))
        ShadcnButton(wd_row, "手动备份到 WebDAV", self.trigger_webdav_backup, variant="secondary").pack(side=tk.LEFT, padx=(0, 8))
        self.btn_toggle_webdav_auto = ShadcnButton(
            wd_row,
            "自动同步（每 24h）：关",
            self.toggle_webdav_auto,
            variant="outline",
        )
        self.btn_toggle_webdav_auto.pack(side=tk.LEFT)

        tk.Frame(ops, bg=BORDER, height=1).pack(fill=tk.X, pady=(0, 10))

        tk.Label(ops, text="HTTPS 纯 IP 证书（Let's Encrypt 自动续期）", font=(FONT_UI, 9, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        self.lbl_ssl_status = tk.Label(ops, text="加载中...", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG)
        self.lbl_ssl_status.pack(anchor="w", pady=(2, 6))
        ssl_row = tk.Frame(ops, bg=CARD)
        ssl_row.pack(fill=tk.X, pady=(0, 6))
        self.ent_ssl_ip = _entry(ssl_row, width=16)
        self.ent_ssl_ip.pack(side=tk.LEFT, fill=tk.X, expand=True, ipady=4, padx=(0, 6))
        ShadcnButton(ssl_row, "申请 / 续期", self.trigger_ssl_renew, variant="secondary", padx=10, pady=4).pack(side=tk.LEFT, padx=(0, 6))
        self.btn_toggle_ssl = ShadcnButton(ssl_row, "启用 HTTPS", self.toggle_ssl_enabled, variant="outline", padx=10, pady=4)
        self.btn_toggle_ssl.pack(side=tk.LEFT)
        self.btn_toggle_ssl_auto = ShadcnButton(
            ops,
            "自动续期（每 12h）：开",
            self.toggle_ssl_auto_renew,
            variant="outline",
            padx=10,
            pady=3,
        )
        self.btn_toggle_ssl_auto.pack(anchor="w", pady=(0, 10))

        tk.Frame(ops, bg=BORDER, height=1).pack(fill=tk.X, pady=(0, 10))

        tk.Label(ops, text="SMTP 发信连通性测试", font=(FONT_UI, 9, "bold"), bg=CARD, fg=FG).pack(anchor="w", pady=(0, 6))
        mail_row = tk.Frame(ops, bg=CARD)
        mail_row.pack(fill=tk.X)
        self.ent_test_email = _entry(mail_row, width=24)
        self.ent_test_email.pack(side=tk.LEFT, fill=tk.X, expand=True, ipady=5, padx=(0, 8))
        ShadcnButton(mail_row, "发送测试邮件", self.send_test_email, variant="outline").pack(side=tk.RIGHT)

        # Card 3: Health JSON Preview
        hcard = _card(bottom, padx=18, pady=16)
        hcard.grid(row=0, column=1, sticky="nsew", padx=(6, 0))

        tk.Label(hcard, text="检测接口 JSON 预览", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        tk.Label(hcard, text="GET /api/v1/health（客户端与监控仅访问精简 JSON）", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG).pack(anchor="w", pady=(2, 10))

        self.txt_health = tk.Text(
            hcard,
            font=(FONT_MONO, 9),
            bg=BG,
            fg=FG,
            relief=tk.FLAT,
            highlightthickness=1,
            highlightbackground=BORDER,
            padx=10,
            pady=8,
            state=tk.DISABLED,
        )
        self.txt_health.pack(fill=tk.BOTH, expand=True)

    def _build_rates_tab(self, parent: tk.Frame) -> None:
        card = _card(parent, padx=20, pady=18)
        card.pack(fill=tk.X, pady=(0, 12))

        top = tk.Frame(card, bg=CARD)
        top.pack(fill=tk.X, pady=(0, 4))
        tk.Label(top, text="每日参考汇率推送（基准：CNY）", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(side=tk.LEFT)
        self.lbl_rates_meta = tk.Label(top, text="加载中...", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG)
        self.lbl_rates_meta.pack(side=tk.RIGHT)

        tk.Label(
            card,
            text="直接通过 GET /api/v1/rates 向全部客户端推送约 160 字节 JSON；默认免费联网拉取（无需 API Key），也可手动修改后推送。",
            font=(FONT_UI, 8),
            bg=CARD,
            fg=MUTED_FG,
        ).pack(anchor="w", pady=(0, 12))

        grid = tk.Frame(card, bg=CARD)
        grid.pack(fill=tk.X, pady=(0, 14))
        self.rate_entries: dict[str, tk.Entry] = {}
        labels = [
            ("HKD", "1 HKD（港币）= CNY"),
            ("USD", "1 USD（美元）= CNY"),
            ("EUR", "1 EUR（欧元）= CNY"),
            ("GBP", "1 GBP（英镑）= CNY"),
        ]
        for idx, (code, label) in enumerate(labels):
            r, c = divmod(idx, 2)
            cell = tk.Frame(grid, bg=CARD)
            cell.grid(row=r, column=c, sticky="ew", padx=(0 if c == 0 else 14, 0), pady=4)
            grid.columnconfigure(c, weight=1)
            tk.Label(cell, text=label, font=(FONT_UI, 9), bg=CARD, fg=FG, width=20, anchor="w").pack(side=tk.LEFT)
            ent = _entry(cell, width=16)
            ent.pack(side=tk.LEFT, fill=tk.X, expand=True, ipady=5)
            self.rate_entries[code] = ent

        btn_row = tk.Frame(card, bg=CARD)
        btn_row.pack(fill=tk.X)
        ShadcnButton(btn_row, "保存并推送汇率", self.save_rates_manual, variant="primary").pack(side=tk.LEFT, padx=(0, 8))
        ShadcnButton(btn_row, "立即联网拉取最新汇率", self.refresh_rates_online, variant="secondary").pack(side=tk.LEFT, padx=(0, 8))
        self.btn_toggle_rates_auto = ShadcnButton(
            btn_row,
            "自动拉取（每 6h）：开",
            self.toggle_rates_auto,
            variant="outline",
        )
        self.btn_toggle_rates_auto.pack(side=tk.LEFT)

        preview_card = _card(parent, padx=18, pady=14)
        preview_card.pack(fill=tk.BOTH, expand=True)
        tk.Label(preview_card, text="推送接口 JSON 预览（GET /api/v1/rates）", font=(FONT_UI, 10, "bold"), bg=CARD, fg=FG).pack(anchor="w", pady=(0, 8))
        self.txt_rates_preview = tk.Text(
            preview_card,
            font=(FONT_MONO, 9),
            bg=BG,
            fg=FG,
            relief=tk.FLAT,
            highlightthickness=1,
            highlightbackground=BORDER,
            padx=10,
            pady=8,
            state=tk.DISABLED,
        )
        self.txt_rates_preview.pack(fill=tk.BOTH, expand=True)

    def _refresh_rates_tab(self) -> None:
        try:
            d = sync_app.get_exchange_rates_dict(include_admin=True)
            rates = d.get("rates") or {}
            for code, ent in self.rate_entries.items():
                val = rates.get(code)
                if val:
                    ent.delete(0, tk.END)
                    ent.insert(0, f"{val / 1_000_000:.6f}")
            pt = d.get("provider_time") or "尚未拉取"
            src = d.get("source") or "server"
            self.lbl_rates_meta.config(text=f"来源：{src} · 数据时间：{pt}")
            self.btn_toggle_rates_auto.set_text(
                "自动拉取（每 6h）：开" if d.get("auto_daily_enabled") else "自动拉取（每 6h）：关"
            )
            pub = sync_app.get_exchange_rates_dict(include_admin=False)
            self.txt_rates_preview.configure(state=tk.NORMAL)
            self.txt_rates_preview.delete("1.0", tk.END)
            self.txt_rates_preview.insert(tk.END, json.dumps(pub, ensure_ascii=False, indent=2))
            self.txt_rates_preview.configure(state=tk.DISABLED)
        except Exception:
            pass

    def save_rates_manual(self) -> None:
        try:
            parsed: dict[str, int] = {}
            for code, ent in self.rate_entries.items():
                raw = ent.get().strip()
                if not raw:
                    continue
                parsed[code] = sync_app._rate_to_micros(float(raw))
            if not parsed:
                messagebox.showwarning("提示", "请至少填写一个币种汇率。")
                return
            sync_app.save_exchange_rates(parsed, source="manual")
            self._refresh_rates_tab()
            self._refresh_logs()
            messagebox.showinfo("保存成功", "已保存并推送最新参考汇率！")
        except Exception as exc:
            messagebox.showerror("保存失败", str(exc))

    def refresh_rates_online(self) -> None:
        def _run() -> None:
            try:
                sync_app.refresh_exchange_rates_from_upstream()
                self.after(0, self._refresh_rates_tab)
                self.after(0, self._refresh_logs)
                self.after(0, lambda: messagebox.showinfo("拉取成功", "已获取最新每日汇率并立即向客户端推送！"))
            except Exception as exc:
                self.after(0, lambda e=exc: messagebox.showerror("拉取失败", str(e)))

        threading.Thread(target=_run, daemon=True).start()

    def toggle_rates_auto(self) -> None:
        d = sync_app.get_exchange_rates_dict(include_admin=True)
        next_on = not bool(d.get("auto_daily_enabled"))
        sync_app.set_exchange_rates_auto_daily(next_on)
        self._refresh_rates_tab()
        if next_on:
            threading.Thread(target=sync_app._maybe_daily_rates_refresh, daemon=True).start()
            messagebox.showinfo("提示", "已开启自动拉取并固化汇率（每 6 小时检查一次）。")
        else:
            messagebox.showinfo("提示", "已关闭自动拉取汇率，当前汇率将保持固化。")

    def _build_ai_tab(self, parent: tk.Frame) -> None:
        card = _card(parent, padx=20, pady=18)
        card.pack(fill=tk.X, pady=(0, 12))

        top_row = tk.Frame(card, bg=CARD)
        top_row.pack(fill=tk.X, pady=(0, 6))
        tk.Label(top_row, text="共享 AI API 配置（仅限登录用户）", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(side=tk.LEFT)
        self.ai_key_badge = tk.Label(
            top_row,
            text="● 未配置密钥",
            font=(FONT_UI, 8, "bold"),
            bg=MUTED_BG,
            fg=MUTED_FG,
            padx=9,
            pady=2,
            highlightthickness=1,
            highlightbackground=BORDER,
        )
        self.ai_key_badge.pack(side=tk.LEFT, padx=(10, 0))

        tk.Label(
            card,
            text="共享 API Key 使用服务端 AES-256-GCM 加密落盘，绝不下发给任何客户端；用户每次成功调用自动计入当月次数，可在「用户管理」中查看并单独调整。",
            font=(FONT_UI, 8),
            bg=CARD,
            fg=MUTED_FG,
        ).pack(anchor="w", pady=(0, 14))

        self.var_ai_enabled = tk.BooleanVar(value=False)
        tk.Checkbutton(
            card,
            text="启用共享 AI 服务（未启用时用户仍可使用自己的 DeepSeek API Key）",
            variable=self.var_ai_enabled,
            bg=CARD,
            fg=FG,
            activebackground=CARD,
            selectcolor=CARD,
            font=(FONT_UI, 9, "bold"),
        ).pack(anchor="w", pady=(0, 12))

        grid = tk.Frame(card, bg=CARD)
        grid.pack(fill=tk.X)
        grid.columnconfigure(1, weight=1)

        tk.Label(grid, text="共享 API Key", font=(FONT_UI, 9), bg=CARD, fg=FG, width=16, anchor="w").grid(row=0, column=0, pady=6, sticky="w")
        self.ent_ai_key = _entry(grid, width=44)
        self.ent_ai_key.configure(show="•")
        self.ent_ai_key.grid(row=0, column=1, pady=6, sticky="ew", ipady=5)

        tk.Label(grid, text="API Base URL", font=(FONT_UI, 9), bg=CARD, fg=FG, width=16, anchor="w").grid(row=1, column=0, pady=6, sticky="w")
        self.ent_ai_base = _entry(grid, width=44)
        self.ent_ai_base.grid(row=1, column=1, pady=6, sticky="ew", ipady=5)

        tk.Label(grid, text="模型名称", font=(FONT_UI, 9), bg=CARD, fg=FG, width=16, anchor="w").grid(row=2, column=0, pady=6, sticky="w")
        row_model = tk.Frame(grid, bg=CARD)
        row_model.grid(row=2, column=1, pady=6, sticky="ew")
        self.ent_ai_model = _entry(row_model, width=22)
        self.ent_ai_model.pack(side=tk.LEFT, ipady=5)

        tk.Label(row_model, text="默认每人每月次数", font=(FONT_UI, 9), bg=CARD, fg=FG).pack(side=tk.LEFT, padx=(20, 8))
        self.ent_ai_limit = _entry(row_model, width=8)
        self.ent_ai_limit.pack(side=tk.LEFT, ipady=5)
        tk.Label(row_model, text="次 / 月（默认 10）", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG).pack(side=tk.LEFT, padx=(6, 0))

        foot = tk.Frame(card, bg=CARD)
        foot.pack(fill=tk.X, pady=(14, 0))
        tk.Label(foot, text="提示：API Key 框留空点击保存将保持现有已加密密钥不变。", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG).pack(side=tk.LEFT)
        ShadcnButton(foot, "保存 AI 配置", self.save_shared_ai_config, variant="primary", padx=16, pady=6).pack(side=tk.RIGHT)
        ShadcnButton(foot, "清除密钥", self.clear_shared_ai_key, variant="destructive", padx=12, pady=6).pack(side=tk.RIGHT, padx=(0, 8))

        # Summary & per-call log card
        sum_card = _card(parent, padx=20, pady=16)
        sum_card.pack(fill=tk.BOTH, expand=True)

        sum_head = tk.Frame(sum_card, bg=CARD)
        sum_head.pack(fill=tk.X)
        tk.Label(sum_head, text="本月共享调用总览与明细", font=(FONT_UI, 10, "bold"), bg=CARD, fg=FG).pack(side=tk.LEFT)
        ShadcnButton(sum_head, "刷新", self._load_shared_ai_fields, variant="outline", padx=10, pady=4, font_size=8).pack(side=tk.RIGHT)

        self.var_ai_month_summary = tk.StringVar(value="加载中...")
        tk.Label(sum_card, textvariable=self.var_ai_month_summary, font=(FONT_UI, 9), bg=CARD, fg=MUTED_FG).pack(anchor="w", pady=(6, 10))

        ai_log_wrap = tk.Frame(sum_card, bg=CARD, highlightthickness=1, highlightbackground=BORDER)
        ai_log_wrap.pack(fill=tk.BOTH, expand=True)
        ai_cols = ("time", "email", "model", "user_count", "prompt_tok", "comp_tok", "total_tok")
        self.ai_log_tree = ttk.Treeview(ai_log_wrap, columns=ai_cols, show="headings", style="Shadcn.Treeview", height=7)
        for key, text, width, anchor in [
            ("time", "调用时间", 142, "center"),
            ("email", "用户邮箱", 195, "w"),
            ("model", "模型", 118, "center"),
            ("user_count", "本月累计次数", 92, "center"),
            ("prompt_tok", "输入 Token", 82, "e"),
            ("comp_tok", "输出 Token", 82, "e"),
            ("total_tok", "总 Token", 82, "e"),
        ]:
            self.ai_log_tree.heading(key, text=text)
            self.ai_log_tree.column(key, width=width, anchor=anchor)
        self.ai_log_tree.pack(fill=tk.BOTH, expand=True)

    def _load_shared_ai_fields(self) -> None:
        try:
            cfg = sync_app._get_shared_ai_config(include_key=False)
            self.var_ai_enabled.set(bool(cfg["enabled"]))
            self.ent_ai_base.delete(0, tk.END)
            self.ent_ai_base.insert(0, cfg["base_url"])
            self.ent_ai_model.delete(0, tk.END)
            self.ent_ai_model.insert(0, cfg["model"])
            self.ent_ai_limit.delete(0, tk.END)
            self.ent_ai_limit.insert(0, str(cfg["default_monthly_limit"]))
            if cfg["configured"]:
                self.ai_key_badge.configure(text="● 已加密配置", bg=OK_BG, fg=OK_FG, highlightbackground=OK_BORDER)
            else:
                self.ai_key_badge.configure(text="● 未配置密钥", bg=MUTED_BG, fg=MUTED_FG, highlightbackground=BORDER)

            month = sync_app._current_ai_month()
            with sync_app.get_db() as db:
                row = db.execute(
                    "SELECT COALESCE(SUM(used_count),0) AS calls, COALESCE(SUM(total_tokens),0) AS toks, COUNT(*) AS users FROM ai_usage_monthly WHERE month = ?",
                    (month,),
                ).fetchone()
                user_counts = {
                    int(r["user_id"]): int(r["used_count"])
                    for r in db.execute(
                        "SELECT user_id, used_count FROM ai_usage_monthly WHERE month = ?",
                        (month,),
                    ).fetchall()
                }
                call_rows = db.execute(
                    """
                    SELECT user_id, email, model, prompt_tokens, completion_tokens, total_tokens, created_at
                    FROM ai_call_logs
                    WHERE month = ?
                    ORDER BY id DESC
                    LIMIT 100
                    """,
                    (month,),
                ).fetchall()
            self.var_ai_month_summary.set(
                f"月份：{month}   ·   总调用次数：{int(row['calls'])} 次   ·   累计 Token：{int(row['toks'])}   ·   活跃人数：{int(row['users'])} 人"
            )
            if hasattr(self, "ai_log_tree"):
                for item in self.ai_log_tree.get_children():
                    self.ai_log_tree.delete(item)
                for cr in call_rows:
                    u_used = user_counts.get(int(cr["user_id"]), 0)
                    self.ai_log_tree.insert(
                        "",
                        tk.END,
                        values=(
                            _fmt_ts(int(cr["created_at"])),
                            cr["email"] or f"用户 #{cr['user_id']}",
                            cr["model"] or "-",
                            f"{u_used} 次",
                            int(cr["prompt_tokens"]),
                            int(cr["completion_tokens"]),
                            int(cr["total_tokens"]),
                        ),
                    )
        except Exception:
            pass

    def save_shared_ai_config(self) -> None:
        base_url = self.ent_ai_base.get().strip().rstrip("/")
        model = self.ent_ai_model.get().strip() or "deepseek-flash"
        if not (base_url.startswith("https://") or base_url.startswith("http://")):
            messagebox.showwarning("地址无效", "API Base URL 必须以 https:// 开头。")
            return
        try:
            default_limit = int(self.ent_ai_limit.get().strip())
            if default_limit < 0 or default_limit > 10000:
                raise ValueError()
        except ValueError:
            messagebox.showwarning("次数无效", "默认每人每月次数必须是 0 ~ 10000 的整数。")
            return
        new_key = self.ent_ai_key.get().strip()
        now = int(time.time())
        with sync_app.get_db() as db:
            existing = db.execute("SELECT encrypted_api_key FROM shared_ai_config WHERE id = 1").fetchone()
            if new_key:
                enc_key = sync_app._encrypt_blob(new_key)
            else:
                enc_key = existing["encrypted_api_key"] if existing else None
            db.execute(
                """
                INSERT INTO shared_ai_config (id, enabled, encrypted_api_key, base_url, model, default_monthly_limit, updated_at)
                VALUES (1, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    enabled = excluded.enabled,
                    encrypted_api_key = excluded.encrypted_api_key,
                    base_url = excluded.base_url,
                    model = excluded.model,
                    default_monthly_limit = excluded.default_monthly_limit,
                    updated_at = excluded.updated_at
                """,
                (1 if self.var_ai_enabled.get() else 0, enc_key, base_url, model, default_limit, now),
            )
        self.ent_ai_key.delete(0, tk.END)
        self._load_shared_ai_fields()
        self._refresh_users()
        messagebox.showinfo("保存成功", "共享 AI 配置已加密保存并立即生效（无需重启服务）。")

    def clear_shared_ai_key(self) -> None:
        if not messagebox.askyesno("确认清除", "确定清除已保存的共享 API Key 并停用共享 AI 吗？"):
            return
        with sync_app.get_db() as db:
            db.execute("UPDATE shared_ai_config SET enabled = 0, encrypted_api_key = NULL, updated_at = ? WHERE id = 1", (int(time.time()),))
        self.ent_ai_key.delete(0, tk.END)
        self._load_shared_ai_fields()
        messagebox.showinfo("已清除", "共享 API Key 已清除。")

    def _build_cards_tab(self, parent: tk.Frame) -> None:
        form_card = _card(parent, padx=18, pady=16)
        form_card.pack(fill=tk.X, pady=(0, 12))
        tk.Label(form_card, text="卡面库推送", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        tk.Label(
            form_card,
            text="新增后客户端打开「选择卡面」时会自动通过 /api/v1/cards 拉取并置顶显示（无需重新打包 APK/IPA）。",
            font=(FONT_UI, 8),
            bg=CARD,
            fg=MUTED_FG,
        ).pack(anchor="w", pady=(2, 10))

        grid = tk.Frame(form_card, bg=CARD)
        grid.pack(fill=tk.X)
        grid.columnconfigure(1, weight=1)
        grid.columnconfigure(3, weight=1)

        tk.Label(grid, text="银行/发行方", font=(FONT_UI, 9), bg=CARD, fg=FG).grid(row=0, column=0, pady=4, sticky="w")
        self.ent_card_issuer = _entry(grid, width=22)
        self.ent_card_issuer.grid(row=0, column=1, padx=(6, 16), pady=4, ipady=4, sticky="ew")

        tk.Label(grid, text="卡面名称", font=(FONT_UI, 9), bg=CARD, fg=FG).grid(row=0, column=2, pady=4, sticky="w")
        self.ent_card_name = _entry(grid, width=26)
        self.ent_card_name.grid(row=0, column=3, padx=(6, 0), pady=4, ipady=4, sticky="ew")

        tk.Label(grid, text="图片 HTTPS URL", font=(FONT_UI, 9), bg=CARD, fg=FG).grid(row=1, column=0, pady=4, sticky="w")
        self.ent_card_url = _entry(grid, width=40)
        self.ent_card_url.grid(row=1, column=1, columnspan=3, padx=(6, 0), pady=4, ipady=4, sticky="ew")

        meta_row = tk.Frame(form_card, bg=CARD)
        meta_row.pack(fill=tk.X, pady=(8, 0))
        tk.Label(meta_row, text="卡组织", font=(FONT_UI, 9), bg=CARD, fg=FG).pack(side=tk.LEFT)
        self.cmb_card_brand = ttk.Combobox(meta_row, values=["UnionPay", "VISA", "Mastercard", "AMEX", "JCB", "Other"], width=12, state="readonly")
        self.cmb_card_brand.set("UnionPay")
        self.cmb_card_brand.pack(side=tk.LEFT, padx=(6, 14))

        tk.Label(meta_row, text="类型", font=(FONT_UI, 9), bg=CARD, fg=FG).pack(side=tk.LEFT)
        self.cmb_card_type = ttk.Combobox(meta_row, values=["Debit", "Credit", "Prepaid", "Charge"], width=10, state="readonly")
        self.cmb_card_type.set("Debit")
        self.cmb_card_type.pack(side=tk.LEFT, padx=(6, 14))

        tk.Label(meta_row, text="等级", font=(FONT_UI, 9), bg=CARD, fg=FG).pack(side=tk.LEFT)
        self.ent_card_level = _entry(meta_row, width=12)
        self.ent_card_level.insert(0, "Standard")
        self.ent_card_level.pack(side=tk.LEFT, padx=(6, 14), ipady=3)

        tk.Label(meta_row, text="国家", font=(FONT_UI, 9), bg=CARD, fg=FG).pack(side=tk.LEFT)
        self.ent_card_country = _entry(meta_row, width=6)
        self.ent_card_country.insert(0, "CN")
        self.ent_card_country.pack(side=tk.LEFT, padx=(6, 0), ipady=3)

        ShadcnButton(meta_row, "添加并推送卡面", self.add_custom_card, variant="primary", padx=14, pady=5).pack(side=tk.RIGHT)

        list_card = _card(parent, padx=18, pady=14)
        list_card.pack(fill=tk.BOTH, expand=True)
        bar = tk.Frame(list_card, bg=CARD)
        bar.pack(fill=tk.X, pady=(0, 8))
        self.lbl_cards_summary = tk.Label(bar, text="已推送自定义卡面", font=(FONT_UI, 10, "bold"), bg=CARD, fg=FG)
        self.lbl_cards_summary.pack(side=tk.LEFT)
        ShadcnButton(bar, "删除选中", self.delete_selected_custom_card, variant="destructive", padx=10, pady=4).pack(side=tk.RIGHT)
        ShadcnButton(bar, "批量导入 JSON/CSV", self.import_custom_cards_file, variant="secondary", padx=10, pady=4).pack(side=tk.RIGHT, padx=(0, 6))
        ShadcnButton(bar, "刷新", self._refresh_cards_tab, variant="outline", padx=10, pady=4).pack(side=tk.RIGHT, padx=(0, 6))

        wrap = tk.Frame(list_card, bg=CARD, highlightthickness=1, highlightbackground=BORDER)
        wrap.pack(fill=tk.BOTH, expand=True)
        cols = ("id", "issuer", "name", "brand", "type", "level", "url")
        self.cards_tree = ttk.Treeview(wrap, columns=cols, show="headings", style="Shadcn.Treeview", height=8)
        for key, text, width, anchor in [
            ("id", "ID", 110, "center"),
            ("issuer", "银行/发行方", 130, "w"),
            ("name", "卡面名称", 180, "w"),
            ("brand", "卡组织", 82, "center"),
            ("type", "类型", 66, "center"),
            ("level", "等级", 82, "center"),
            ("url", "图片 URL", 260, "w"),
        ]:
            self.cards_tree.heading(key, text=text)
            self.cards_tree.column(key, width=width, anchor=anchor)
        cy = ttk.Scrollbar(wrap, orient="vertical", command=self.cards_tree.yview)
        cx = ttk.Scrollbar(wrap, orient="horizontal", command=self.cards_tree.xview)
        self.cards_tree.configure(yscrollcommand=cy.set, xscrollcommand=cx.set)
        cy.pack(side=tk.RIGHT, fill=tk.Y)
        cx.pack(side=tk.BOTTOM, fill=tk.X)
        self.cards_tree.pack(fill=tk.BOTH, expand=True)
        self._refresh_cards_tab()

    def _refresh_cards_tab(self) -> None:
        if not hasattr(self, "cards_tree"):
            return
        for item in self.cards_tree.get_children():
            self.cards_tree.delete(item)
        try:
            custom = sync_app.list_custom_card_artworks()
            base_count = len(sync_app._load_base_card_catalog())
            if hasattr(self, "lbl_cards_summary"):
                self.lbl_cards_summary.config(
                    text=f"自定义推送 {len(custom)} 张 · 基线库 {base_count} 张（共 {len(custom) + base_count} 张）"
                )
            for c in custom:
                self.cards_tree.insert(
                    "",
                    tk.END,
                    values=(c["id"], c["issuer"], c["name"], c["brand"], c["type"], c["level"], c["imageUrl"]),
                )
        except Exception:
            pass

    def import_custom_cards_file(self) -> None:
        path = filedialog.askopenfilename(
            title="选择卡面 JSON 或 CSV 文件",
            filetypes=[("JSON/CSV 文件", "*.json *.csv"), ("所有文件", "*.*")],
        )
        if not path:
            return
        added = 0
        skipped = 0
        try:
            p = Path(path)
            raw_text = p.read_text(encoding="utf-8-sig")
            items: list[dict] = []
            if p.suffix.lower() == ".csv":
                import csv
                import io
                reader = csv.DictReader(io.StringIO(raw_text))
                items = [dict(row) for row in reader]
            else:
                data = json.loads(raw_text)
                if isinstance(data, dict) and isinstance(data.get("cards"), list):
                    items = [x for x in data["cards"] if isinstance(x, dict)]
                elif isinstance(data, list):
                    items = [x for x in data if isinstance(x, dict)]
            for item in items:
                issuer = str(item.get("issuer") or item.get("bank") or "").strip()
                name = str(item.get("name") or "").strip()
                url = str(item.get("imageUrl") or item.get("image_url") or item.get("url") or "").strip()
                if not issuer or not name or not url.startswith("https://"):
                    skipped += 1
                    continue
                sync_app.add_custom_card_artwork(
                    issuer=issuer,
                    name=name,
                    image_url=url,
                    brand=str(item.get("brand") or "UnionPay"),
                    card_type=str(item.get("type") or "Debit"),
                    level=str(item.get("level") or "Standard"),
                    country=str(item.get("country") or "CN"),
                    preview_url=str(item.get("previewUrl") or item.get("preview_url") or url),
                )
                added += 1
            self._refresh_cards_tab()
            messagebox.showinfo("批量导入完成", f"成功导入/更新 {added} 张卡面，跳过无效记录 {skipped} 条。")
        except Exception as exc:
            messagebox.showerror("导入失败", str(exc))

    def add_custom_card(self) -> None:
        try:
            card = sync_app.add_custom_card_artwork(
                issuer=self.ent_card_issuer.get(),
                name=self.ent_card_name.get(),
                image_url=self.ent_card_url.get(),
                brand=self.cmb_card_brand.get(),
                card_type=self.cmb_card_type.get(),
                level=self.ent_card_level.get().strip() or "Standard",
                country=self.ent_card_country.get().strip() or "CN",
            )
            self.ent_card_name.delete(0, tk.END)
            self.ent_card_url.delete(0, tk.END)
            self._refresh_cards_tab()
            messagebox.showinfo("推送成功", f"卡面「{card['issuer']} · {card['name']}」已加入 /api/v1/cards，客户端打开卡面库即可看到！")
        except Exception as exc:
            messagebox.showwarning("添加失败", str(exc))

    def delete_selected_custom_card(self) -> None:
        sel = self.cards_tree.selection()
        if not sel:
            messagebox.showinfo("提示", "请先选中一条自定义卡面。")
            return
        vals = self.cards_tree.item(sel[0], "values")
        cid, name = str(vals[0]), str(vals[2])
        if not messagebox.askyesno("确认删除", f"确定删除卡面「{name}」吗？"):
            return
        sync_app.delete_custom_card_artwork(cid)
        self._refresh_cards_tab()

    def _build_users_tab(self, parent: tk.Frame) -> None:
        card = _card(parent, padx=18, pady=16)
        card.pack(fill=tk.BOTH, expand=True)

        bar = tk.Frame(card, bg=CARD)
        bar.pack(fill=tk.X, pady=(0, 12))

        left = tk.Frame(bar, bg=CARD)
        left.pack(side=tk.LEFT)
        tk.Label(left, text="用户列表", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        tk.Label(left, text="仅显示账户元数据，所有账本内容全程 AES-256-GCM 加密不可解密", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG).pack(anchor="w")

        right = tk.Frame(bar, bg=CARD)
        right.pack(side=tk.RIGHT)
        ShadcnButton(right, "刷新", self._refresh_users, variant="outline", padx=11, pady=5).pack(side=tk.LEFT, padx=(0, 6))
        ShadcnButton(right, "调整 AI 次数", self.edit_selected_user_ai_limit, variant="outline", padx=11, pady=5).pack(side=tk.LEFT, padx=(0, 6))
        ShadcnButton(right, "切换测试用户", self.toggle_selected_user_beta, variant="outline", padx=11, pady=5).pack(side=tk.LEFT, padx=(0, 6))
        ShadcnButton(right, "冻结 / 解冻", self.toggle_selected_user, variant="secondary", padx=11, pady=5).pack(side=tk.LEFT, padx=(0, 6))
        ShadcnButton(right, "删除账号", self.delete_selected_user, variant="destructive", padx=11, pady=5).pack(side=tk.LEFT)

        table_wrap = tk.Frame(card, bg=CARD, highlightthickness=1, highlightbackground=BORDER)
        table_wrap.pack(fill=tk.BOTH, expand=True)

        cols = ("id", "email", "nickname", "status", "beta", "version", "login_ip", "ai_quota", "snaps", "device", "sync_at", "bytes")
        self.tree = ttk.Treeview(table_wrap, columns=cols, show="headings", style="Shadcn.Treeview")
        for key, text, width, anchor in [
            ("id", "ID", 42, "center"),
            ("email", "邮箱", 175, "w"),
            ("nickname", "昵称", 88, "w"),
            ("status", "状态", 60, "center"),
            ("beta", "测试用户", 64, "center"),
            ("version", "版本", 66, "center"),
            ("login_ip", "登录 IP（地域）", 175, "w"),
            ("ai_quota", "本月 AI", 88, "center"),
            ("snaps", "快照 / 最新版", 104, "center"),
            ("device", "最近设备", 96, "w"),
            ("sync_at", "最近同步", 138, "center"),
            ("bytes", "密文占用", 80, "e"),
        ]:
            self.tree.heading(key, text=text)
            self.tree.column(key, width=width, anchor=anchor)
        y_scroll = ttk.Scrollbar(table_wrap, orient="vertical", command=self.tree.yview)
        x_scroll = ttk.Scrollbar(table_wrap, orient="horizontal", command=self.tree.xview)
        self.tree.configure(yscrollcommand=y_scroll.set, xscrollcommand=x_scroll.set)
        y_scroll.pack(side=tk.RIGHT, fill=tk.Y)
        x_scroll.pack(side=tk.BOTTOM, fill=tk.X)
        self.tree.pack(fill=tk.BOTH, expand=True)

    def _build_logs_tab(self, parent: tk.Frame) -> None:
        card = _card(parent, padx=18, pady=16)
        card.pack(fill=tk.BOTH, expand=True)

        bar = tk.Frame(card, bg=CARD)
        bar.pack(fill=tk.X, pady=(0, 10))
        tk.Label(bar, text="实时运行日志（sync_server.log）", font=(FONT_UI, 11, "bold"), bg=CARD, fg=FG).pack(side=tk.LEFT)

        right = tk.Frame(bar, bg=CARD)
        right.pack(side=tk.RIGHT)
        self.var_auto_log = tk.BooleanVar(value=True)
        tk.Checkbutton(
            right,
            text="自动刷新",
            variable=self.var_auto_log,
            bg=CARD,
            fg=MUTED_FG,
            activebackground=CARD,
            selectcolor=CARD,
            font=(FONT_UI, 9),
        ).pack(side=tk.LEFT, padx=(0, 10))
        ShadcnButton(right, "打开日志目录", self.open_logs_dir, variant="outline", padx=11, pady=5).pack(side=tk.LEFT, padx=(0, 6))
        ShadcnButton(right, "刷新", self._refresh_logs, variant="secondary", padx=11, pady=5).pack(side=tk.LEFT)

        self.txt_logs = scrolledtext.ScrolledText(
            card,
            font=(FONT_MONO, 9),
            bg="#09090B",
            fg="#E4E4E7",
            insertbackground="#E4E4E7",
            relief=tk.FLAT,
            padx=12,
            pady=10,
        )
        self.txt_logs.pack(fill=tk.BOTH, expand=True)

    # --- Process Control ---

    def _venv_python(self) -> str:
        candidate = BASE_DIR / ".venv" / "Scripts" / "python.exe"
        return str(candidate) if candidate.exists() else sys.executable

    def start_server(self) -> None:
        if self._check_http_health(timeout=0.8) is not None:
            messagebox.showinfo("提示", f"端口 {self.settings.port} 已有服务端在运行中。")
            return
        if self.proc is not None and self.proc.poll() is None:
            return
        self.settings = sync_app.Settings()
        creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        try:
            self.proc = subprocess.Popen(
                [self._venv_python(), str(BASE_DIR / "app.py")],
                cwd=str(BASE_DIR),
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                creationflags=creationflags,
            )
            self.status_badge.configure(text="● 启动中...", bg=WARN_BG, fg=WARN, highlightbackground=WARN_BORDER)
        except Exception as exc:
            messagebox.showerror("启动失败", f"无法启动服务端进程：{exc}")

    def stop_server(self) -> None:
        if self.proc is not None and self.proc.poll() is None:
            try:
                self.proc.terminate()
                self.proc.wait(timeout=4)
            except Exception:
                self.proc.kill()
            self.proc = None
        if os.name == "nt":
            ps_cmd = (
                f"Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | "
                f"Where-Object {{ $_.CommandLine -like '*{BASE_DIR}*app.py*' }} | "
                f"ForEach-Object {{ Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }}"
            )
            subprocess.run(
                ["powershell", "-NoProfile", "-Command", ps_cmd],
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
                check=False,
            )
        self.status_badge.configure(text="● 已停止", bg=MUTED_BG, fg=MUTED_FG, highlightbackground=BORDER)
        self.after(600, self._refresh_status)

    def restart_server(self) -> None:
        self.stop_server()
        self.after(1400, self.start_server)

    # --- Status & Health ---

    def _check_http_health(self, timeout: float = 1.2) -> dict | None:
        url = f"http://127.0.0.1:{self.settings.port}/api/v1/health"
        try:
            with urllib.request.urlopen(url, timeout=timeout) as resp:
                if resp.status == 200:
                    return json.loads(resp.read().decode("utf-8"))
        except Exception:
            return None
        return None

    def _refresh_status(self) -> None:
        try:
            with sync_app.get_db() as db:
                u_cnt = int(db.execute("SELECT COUNT(*) AS c FROM users").fetchone()["c"])
                s_cnt = int(db.execute("SELECT COUNT(*) AS c FROM ledger_snapshots").fetchone()["c"])
            self.var_users.set(str(u_cnt))
            self.var_snaps.set(str(s_cnt))
            self.var_dbsize.set(_fmt_bytes(sync_app._db_total_bytes()))
        except Exception:
            pass

        def _probe() -> None:
            data = self._check_http_health()
            if not self._closing:
                self.after(0, lambda: self._apply_health(data))

        threading.Thread(target=_probe, daemon=True).start()

    def _apply_health(self, data: dict | None) -> None:
        self.sub_label.configure(
            text=f"监听 {self.settings.host}:{self.settings.port} · 纯 JSON 接口（无 Web 后台）· GZip 已启用"
        )
        self.txt_health.configure(state=tk.NORMAL)
        self.txt_health.delete("1.0", tk.END)
        if data and data.get("ok"):
            self.status_badge.configure(text="● 运行中", bg=OK_BG, fg=OK_FG, highlightbackground=OK_BORDER)
            up_s = int(data.get("uptime_seconds", 0))
            reg = "开放注册" if data.get("allow_registration") else "暂停注册"
            self.var_uptime.set(f"{sync_app._format_uptime(up_s)} · {reg}")
            self.btn_toggle_reg.set_text("暂停新用户注册" if data.get("allow_registration") else "恢复开放注册")
            self.btn_start.set_disabled(True)
            self.btn_stop.set_disabled(False)
            self.txt_health.insert(tk.END, json.dumps(data, ensure_ascii=False, indent=2))
        else:
            if self.proc is not None and self.proc.poll() is None:
                self.status_badge.configure(text="● 启动中...", bg=WARN_BG, fg=WARN, highlightbackground=WARN_BORDER)
            else:
                self.status_badge.configure(text="● 已停止", bg=MUTED_BG, fg=MUTED_FG, highlightbackground=BORDER)
            reg = "开放注册" if self.settings.allow_registration else "暂停注册"
            self.var_uptime.set(f"未运行 · {reg}")
            self.btn_toggle_reg.set_text("暂停新用户注册" if self.settings.allow_registration else "恢复开放注册")
            self.btn_start.set_disabled(False)
            self.btn_stop.set_disabled(True)
            self.txt_health.insert(tk.END, json.dumps({"ok": False, "status": "stopped"}, ensure_ascii=False, indent=2))
        self.txt_health.configure(state=tk.DISABLED)
        self._refresh_webdav_status()

    def _poll_tick(self) -> None:
        if self._closing:
            return
        self._refresh_status()
        if self.var_auto_log.get():
            self._refresh_logs()
        st = sync_app.get_webdav_backup_state()
        if st.get("auto_24h_enabled") and st.get("configured"):
            last_ts = int(st.get("last_backup_at") or 0)
            if time.time() - last_ts >= 86400:
                threading.Thread(target=sync_app._maybe_24h_webdav_auto_backup, daemon=True).start()
        rt = sync_app.get_exchange_rates_dict(include_admin=True)
        if sync_app._rates_due_for_refresh(rt):
            threading.Thread(target=sync_app._maybe_daily_rates_refresh, daemon=True).start()
        self.after(2500, self._poll_tick)

    def _refresh_all(self) -> None:
        self._refresh_status()
        self._refresh_users()
        self._refresh_logs()
        self._load_app_update_fields()
        self._load_shared_ai_fields()
        self._refresh_ssl_status()
        self._refresh_webdav_status()
        self._refresh_rates_tab()
        self._refresh_cards_tab()

    # --- App Update Publisher ---

    def _load_app_update_fields(self) -> None:
        try:
            channel = self.var_upd_channel.get() if hasattr(self, "var_upd_channel") else "stable"
            beta = sync_app._get_beta_update_dict()
            if hasattr(self, "beta_status_badge"):
                if beta.get("enabled") and beta.get("version"):
                    self.beta_status_badge.configure(
                        text=f"● 测试版已开启 v{beta['version']}",
                        bg=OK_BG,
                        fg=OK_FG,
                        highlightbackground=OK_BORDER,
                    )
                else:
                    self.beta_status_badge.configure(
                        text="● 测试版未开启",
                        bg=MUTED_BG,
                        fg=MUTED_FG,
                        highlightbackground=BORDER,
                    )
            d = beta if channel == "beta" else sync_app._get_app_update_dict()
            self.ent_upd_ver.delete(0, tk.END)
            self.ent_upd_ver.insert(0, d.get("version", sync_app.APP_VERSION if channel == "stable" else ""))
            self.ent_upd_url.delete(0, tk.END)
            self.ent_upd_url.insert(0, d.get("download_url", ""))
            self.txt_upd_notes.delete("1.0", tk.END)
            self.txt_upd_notes.insert("1.0", d.get("notes", ""))
            self.var_upd_force.set(bool(d.get("force_update", False)))
        except Exception:
            pass

    def disable_beta_update(self) -> None:
        with sync_app.get_db() as db:
            db.execute(
                """
                INSERT INTO app_beta_update_config (id, enabled, updated_at)
                VALUES (1, 0, ?)
                ON CONFLICT(id) DO UPDATE SET enabled = 0, updated_at = excluded.updated_at
                """,
                (int(time.time()),),
            )
        sync_app.logger.info("GUI disabled beta update push")
        self._load_app_update_fields()
        messagebox.showinfo("已停用", "测试版定向推送已停用，所有用户将仅接收正式版。")

    def save_app_update(self) -> None:
        channel = self.var_upd_channel.get() if hasattr(self, "var_upd_channel") else "stable"
        version = self.ent_upd_ver.get().strip().lstrip("vV")
        if not re.match(r"^\d+\.\d+\.\d+$", version):
            messagebox.showwarning("版本号无效", "请输入 x.y.z 格式的版本号（例如 1.1.3）。")
            return
        download_url = self.ent_upd_url.get().strip()
        if download_url:
            if not download_url.startswith("https://"):
                messagebox.showwarning("下载地址无效", "Android 客户端强制要求 HTTPS 下载链接，请输入以 https:// 开头的 .apk 直链。")
                return
            if not download_url.lower().split("?")[0].endswith(".apk"):
                messagebox.showwarning("下载地址无效", "下载地址需指向 .apk 文件直链。")
                return
        notes = self.txt_upd_notes.get("1.0", tk.END).strip()
        force = 1 if self.var_upd_force.get() else 0
        now = int(time.time())
        with sync_app.get_db() as db:
            if channel == "beta":
                db.execute(
                    """
                    INSERT INTO app_beta_update_config (id, enabled, version, download_url, notes, force_update, updated_at)
                    VALUES (1, 1, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        enabled = 1,
                        version = excluded.version,
                        download_url = excluded.download_url,
                        notes = excluded.notes,
                        force_update = excluded.force_update,
                        updated_at = excluded.updated_at
                    """,
                    (version, download_url, notes, force, now),
                )
            else:
                db.execute(
                    """
                    INSERT INTO app_update_config (id, version, download_url, notes, force_update, updated_at)
                    VALUES (1, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        version = excluded.version,
                        download_url = excluded.download_url,
                        notes = excluded.notes,
                        force_update = excluded.force_update,
                        updated_at = excluded.updated_at
                    """,
                    (version, download_url, notes, force, now),
                )
        self._load_app_update_fields()
        if channel == "beta":
            sync_app.logger.info("GUI published BETA app update v%s -> %s", version, download_url or "(empty)")
            messagebox.showinfo("测试版发布成功", f"测试版 v{version} 已启用。\n仅在「用户管理」中标记为测试用户的登录账号会收到此更新！")
        else:
            sync_app.logger.info("GUI published app update v%s -> %s", version, download_url or "(empty)")
            messagebox.showinfo("发布成功", f"国内直连更新源已更新为 v{version}。\n客户端检查 /api/v1/app/update 时立即生效！")

    # --- Operations ---

    def toggle_registration(self) -> None:
        next_allow = not self.settings.allow_registration
        self.settings.set_allow_registration(next_allow)
        sync_app.logger.info("GUI toggled allow_registration=%s", next_allow)
        self._refresh_status()
        messagebox.showinfo("提示", "已切换注册状态。若服务正在运行，请点右上角「重启」使其立即生效。")

    def trigger_backup(self) -> None:
        try:
            dest = sync_app.perform_sqlite_hot_backup()
            messagebox.showinfo("热备份成功", f"已生成备份：\n{dest.name}\n大小：{_fmt_bytes(dest.stat().st_size)}")
            self._refresh_logs()
        except Exception as exc:
            messagebox.showerror("热备份失败", str(exc))

    # --- Let's Encrypt IP SSL Auto-Renewal ---

    def _refresh_ssl_status(self) -> None:
        try:
            cfg = ssl_manager.load_config()
            info = ssl_manager.inspect_cert()
            if hasattr(self, "ent_ssl_ip") and not self.ent_ssl_ip.get().strip():
                if cfg.get("public_ip"):
                    self.ent_ssl_ip.insert(0, str(cfg["public_ip"]))
            if info["exists"]:
                hrs = info["remaining_hours"]
                days = hrs / 24.0
                state = "有效" if hrs >= 24 else "即将过期"
                https_port = int(cfg.get("https_port") or (self.settings.port + 1))
                mode_label = (
                    f"双栈已启用（HTTP :{self.settings.port} + HTTPS :{https_port}）"
                    if cfg.get("enabled")
                    else f"未启用 HTTPS（仅 HTTP :{self.settings.port}）"
                )
                text = f"● {state} · 剩余 {hrs:.1f} 小时（{days:.1f} 天） · {mode_label}"
            else:
                text = f"● 无证书 · {'待申请' if cfg.get('public_ip') else '请先填公网 IP'}（需放行 TCP 80）"
            if hasattr(self, "lbl_ssl_status"):
                self.lbl_ssl_status.configure(text=text)
            if hasattr(self, "btn_toggle_ssl"):
                self.btn_toggle_ssl.set_text("停用 HTTPS" if cfg.get("enabled") else "启用 HTTPS")
            if hasattr(self, "btn_toggle_ssl_auto"):
                self.btn_toggle_ssl_auto.set_text(
                    "自动续期（每 12h）：开" if cfg.get("auto_renew", True) else "自动续期（每 12h）：关"
                )
        except Exception:
            pass

    def toggle_ssl_enabled(self) -> None:
        cfg = ssl_manager.load_config()
        next_enabled = not bool(cfg.get("enabled", False))
        if next_enabled and not ssl_manager.inspect_cert()["exists"]:
            messagebox.showwarning("缺少证书", "请先点击「申请 / 续期」获取证书后再启用 HTTPS。")
            return
        cfg["enabled"] = next_enabled
        ssl_manager.save_config(cfg)
        self._refresh_ssl_status()
        messagebox.showinfo(
            "HTTPS 设置已更新",
            f"已{'启用' if next_enabled else '停用'} HTTPS，请点击右上角「重启」使变更生效。",
        )

    def toggle_ssl_auto_renew(self) -> None:
        cfg = ssl_manager.load_config()
        cfg["auto_renew"] = not bool(cfg.get("auto_renew", True))
        ssl_manager.save_config(cfg)
        self._refresh_ssl_status()

    def trigger_ssl_renew(self) -> None:
        ip = self.ent_ssl_ip.get().strip() if hasattr(self, "ent_ssl_ip") else ""
        if not ip:
            messagebox.showwarning("缺少 IP", "请输入服务器公网 IPv4 地址（例如 8.133.211.34）。")
            return
        self.lbl_ssl_status.configure(text="● 正在申请/续期证书，请稍候...")

        def _work() -> None:
            ok, msg = ssl_manager.issue_or_renew_ip_cert(ip)

            def _done() -> None:
                self._refresh_ssl_status()
                if ok:
                    cfg = ssl_manager.load_config()
                    if cfg.get("enabled"):
                        self.restart_server()
                    messagebox.showinfo("证书更新成功", f"{msg}\n\n已启用 HTTPS 时会自动重启服务加载新证书。")
                else:
                    messagebox.showerror("证书申请/续期失败", msg)

            self.after(0, _done)

        threading.Thread(target=_work, daemon=True).start()

    def _start_ssl_auto_renew_loop(self) -> None:
        def _loop() -> None:
            # First check 60s after GUI startup so an expiring short-lived cert renews promptly.
            wait_seconds = 60
            while not self._closing:
                time.sleep(wait_seconds)
                wait_seconds = 12 * 3600
                if self._closing:
                    break
                try:
                    cfg = ssl_manager.load_config()
                    if not cfg.get("auto_renew", True) or not cfg.get("public_ip"):
                        continue
                    if not ssl_manager.needs_renewal():
                        continue
                    ok, msg = ssl_manager.issue_or_renew_ip_cert(str(cfg["public_ip"]))
                    sync_app.logger.info("SSL auto-renew result ok=%s msg=%s", ok, msg)
                    if ok and cfg.get("enabled"):
                        self.after(0, self.restart_server)
                    self.after(0, self._refresh_ssl_status)
                except Exception:
                    pass

        threading.Thread(target=_loop, daemon=True).start()

    def _refresh_webdav_status(self) -> None:
        try:
            st = sync_app.get_webdav_backup_state()
            configured = bool(st.get("configured"))
            auto_on = bool(st.get("auto_24h_enabled"))
            last_ts = int(st.get("last_backup_at") or 0)
            last_status = str(st.get("last_status") or "").strip()
            last_file = str(st.get("last_filename") or "").strip()
            last_bytes = int(st.get("last_bytes") or 0)

            if last_ts > 0:
                last_str = time.strftime("%Y-%m-%d %H:%M", time.localtime(last_ts))
                elapsed = max(0, int(time.time()) - last_ts)
                if elapsed < 60:
                    ago = "刚刚"
                elif elapsed < 3600:
                    ago = f"{elapsed // 60} 分钟前"
                elif elapsed < 86400:
                    ago = f"{elapsed // 3600} 小时前"
                else:
                    ago = f"{elapsed // 86400} 天前"
                time_part = f"上次同步：{last_str}（{ago}）"
            else:
                time_part = "上次同步：从未备份"

            if not configured:
                self.lbl_webdav_status.config(
                    text="未配置 WEBDAV_BACKUP_* 环境变量，请先点击「打开 .env」填写。",
                    fg=MUTED_FG,
                )
            else:
                parts = [time_part]
                if last_bytes > 0 and last_file:
                    parts.append(f"{_fmt_bytes(last_bytes)}")
                if last_status:
                    parts.append(last_status)
                if auto_on and last_ts > 0:
                    remain = max(0, 86400 - (int(time.time()) - last_ts))
                    if remain <= 60:
                        parts.append("即将自动同步")
                    elif remain < 3600:
                        parts.append(f"下次约 {remain // 60} 分钟后")
                    else:
                        parts.append(f"下次约 {remain / 3600:.1f} 小时后")
                is_err = "失败" in last_status or "错误" in last_status
                self.lbl_webdav_status.config(
                    text=" · ".join(parts),
                    fg=DANGER if is_err else (OK_FG if last_ts > 0 else MUTED_FG),
                )
            self.btn_toggle_webdav_auto.set_text(
                "自动同步（每 24h）：开" if auto_on else "自动同步（每 24h）：关"
            )
        except Exception as exc:
            try:
                self.lbl_webdav_status.config(text=f"状态读取异常：{exc}", fg=DANGER)
            except Exception:
                pass

    def trigger_webdav_backup(self) -> None:
        def _run() -> None:
            try:
                res = sync_app.perform_webdav_full_backup()
                self.after(0, self._refresh_webdav_status)
                self.after(0, self._refresh_logs)
                self.after(
                    0,
                    lambda: messagebox.showinfo(
                        "WebDAV 备份成功",
                        f"已上传最新数据库备份：\n{res['filename']}\n大小：{_fmt_bytes(res['size_bytes'])}\n状态：HTTP {res['http_status']}",
                    ),
                )
            except Exception as exc:
                self.after(0, lambda e=exc: messagebox.showerror("WebDAV 备份失败", str(e)))

        threading.Thread(target=_run, daemon=True).start()

    def toggle_webdav_auto(self) -> None:
        st = sync_app.get_webdav_backup_state()
        next_on = not bool(st.get("auto_24h_enabled"))
        sync_app.set_webdav_auto_sync(next_on)
        self._refresh_webdav_status()
        if next_on:
            threading.Thread(target=sync_app._maybe_24h_webdav_auto_backup, daemon=True).start()
            messagebox.showinfo("提示", "已开启 WebDAV 每 24 小时自动备份。")
        else:
            messagebox.showinfo("提示", "已关闭 WebDAV 每 24 小时自动备份。")

    def send_test_email(self) -> None:
        to_email = self.ent_test_email.get().strip().lower()
        if not to_email or not sync_app.EMAIL_RE.match(to_email):
            messagebox.showwarning("提示", "请输入有效的收件邮箱地址。")
            return
        self.settings = sync_app.Settings()
        if not self.settings.smtp_host:
            messagebox.showwarning("未配置 SMTP", "请先点击「打开 .env」填写 SMTP_HOST / SMTP_USER / SMTP_PASS。")
            return

        def _send() -> None:
            try:
                from email.message import EmailMessage

                from_header, envelope_from = sync_app._build_from_header()
                msg = EmailMessage()
                msg["Subject"] = "【FreeMyFinance】SMTP 发信连通性测试成功"
                msg["From"] = from_header
                msg["To"] = to_email
                msg.set_content("恭喜！FreeMyFinance 云同步服务端 SMTP 邮箱配置已连通。")
                sync_app._deliver_email_message(msg, envelope_from, to_email)
                self.after(0, lambda: messagebox.showinfo("发送成功", f"测试邮件已发往 {to_email}，请查收！"))
            except Exception as exc:
                self.after(0, lambda: messagebox.showerror("发送失败", str(exc)))

        threading.Thread(target=_send, daemon=True).start()

    def open_env_file(self) -> None:
        env_file = BASE_DIR / ".env"
        if not env_file.exists():
            example = BASE_DIR / ".env.example"
            if example.exists():
                env_file.write_text(example.read_text(encoding="utf-8"), encoding="utf-8")
        if os.name == "nt":
            os.startfile(str(env_file))

    def open_data_dir(self) -> None:
        if os.name == "nt":
            os.startfile(str(self.settings.data_dir))

    def open_logs_dir(self) -> None:
        if os.name == "nt":
            os.startfile(str(self.settings.log_dir))

    # --- Users ---

    def _refresh_users(self) -> None:
        for item in self.tree.get_children():
            self.tree.delete(item)
        try:
            cfg = sync_app._get_shared_ai_config(include_key=False)
            default_lim = int(cfg["default_monthly_limit"])
            cur_month = sync_app._current_ai_month()
            with sync_app.get_db() as db:
                rows = db.execute(
                    """
                    SELECT
                        u.id, u.email, u.nickname, u.is_disabled, u.is_beta_tester,
                        u.last_app_version, u.last_login_ip, u.last_login_region,
                        u.last_sync_at, u.ai_monthly_limit,
                        COALESCE(au.used_count, 0) AS ai_used,
                        COUNT(s.id) AS snapshot_count,
                        COALESCE(MAX(s.revision), 0) AS latest_revision,
                        COALESCE(
                            SUM(LENGTH(s.encrypted_payload) + COALESCE(LENGTH(s.encrypted_rules), 0) + COALESCE(LENGTH(s.encrypted_settings), 0)),
                            0
                        ) AS encrypted_bytes,
                        (SELECT s2.device_name FROM ledger_snapshots s2 WHERE s2.user_id = u.id ORDER BY s2.revision DESC LIMIT 1) AS latest_device,
                        (SELECT s2.created_at FROM ledger_snapshots s2 WHERE s2.user_id = u.id ORDER BY s2.revision DESC LIMIT 1) AS latest_snap_at
                    FROM users u
                    LEFT JOIN ai_usage_monthly au ON au.user_id = u.id AND au.month = ?
                    LEFT JOIN ledger_snapshots s ON s.user_id = u.id
                    GROUP BY u.id
                    ORDER BY u.id DESC
                    """,
                    (cur_month,),
                ).fetchall()
            for r in rows:
                nick = (r["nickname"] or "").strip() or r["email"].split("@")[0]
                st = "已冻结" if r["is_disabled"] else "正常"
                beta_txt = "测试" if int(r["is_beta_tester"] or 0) != 0 else "-"
                ver_raw = str(r["last_app_version"] or "").strip()
                ver_txt = f"v{ver_raw}" if ver_raw else "-"
                ip_raw = str(r["last_login_ip"] or "").strip()
                region_raw = str(r["last_login_region"] or "").strip()
                ip_txt = f"{ip_raw}（{region_raw}）" if (ip_raw and region_raw) else (ip_raw or "-")
                override_lim = r["ai_monthly_limit"]
                eff_lim = int(override_lim) if override_lim is not None else default_lim
                ai_quota_txt = f"{int(r['ai_used'])} / {eff_lim}{'*' if override_lim is not None else ''}"
                snaps = f"{r['snapshot_count']} 份 / rev {r['latest_revision']}"
                ts = int(r["latest_snap_at"] or r["last_sync_at"] or 0) or None
                self.tree.insert(
                    "",
                    tk.END,
                    values=(
                        r["id"],
                        r["email"],
                        nick,
                        st,
                        beta_txt,
                        ver_txt,
                        ip_txt,
                        ai_quota_txt,
                        snaps,
                        r["latest_device"] or "-",
                        _fmt_ts(ts),
                        _fmt_bytes(int(r["encrypted_bytes"])),
                    ),
                )
        except Exception:
            pass

    def toggle_selected_user_beta(self) -> None:
        sel = self.tree.selection()
        if not sel:
            messagebox.showinfo("提示", "请先在列表中选中一个用户。")
            return
        vals = self.tree.item(sel[0], "values")
        uid, email, cur_beta = int(vals[0]), vals[1], vals[4]
        next_beta = 0 if cur_beta == "测试" else 1
        with sync_app.get_db() as db:
            db.execute("UPDATE users SET is_beta_tester = ? WHERE id = ?", (next_beta, uid))
        sync_app.logger.info("GUI toggled beta tester user=%s beta=%s", email, next_beta)
        self._refresh_users()
        label = "已设为测试用户（将接收测试版推送）" if next_beta else "已取消测试用户（仅接收正式版）"
        messagebox.showinfo("更新成功", f"{email}\n{label}")

    def edit_selected_user_ai_limit(self) -> None:
        sel = self.tree.selection()
        if not sel:
            messagebox.showinfo("提示", "请先在列表中选中一个用户。")
            return
        vals = self.tree.item(sel[0], "values")
        uid, email = int(vals[0]), vals[1]
        cur_month = sync_app._current_ai_month()
        with sync_app.get_db() as db:
            u_row = db.execute("SELECT ai_monthly_limit FROM users WHERE id = ?", (uid,)).fetchone()
            a_row = db.execute("SELECT used_count FROM ai_usage_monthly WHERE user_id = ? AND month = ?", (uid, cur_month)).fetchone()
        cur_override = u_row["ai_monthly_limit"] if u_row else None
        cur_used = int(a_row["used_count"]) if a_row else 0

        dlg = tk.Toplevel(self)
        dlg.title(f"调整 AI 额度 · {email}")
        dlg.geometry("380x230")
        dlg.resizable(False, False)
        dlg.configure(bg=CARD)
        dlg.transient(self)
        dlg.grab_set()

        wrap = tk.Frame(dlg, bg=CARD, padx=20, pady=16)
        wrap.pack(fill=tk.BOTH, expand=True)
        tk.Label(wrap, text=f"账号：{email}", font=(FONT_UI, 9, "bold"), bg=CARD, fg=FG).pack(anchor="w")
        tk.Label(wrap, text=f"当前月份（{cur_month}）已使用：{cur_used} 次", font=(FONT_UI, 8), bg=CARD, fg=MUTED_FG).pack(anchor="w", pady=(2, 12))

        tk.Label(wrap, text="自定义每月上限（留空则跟随全局默认）", font=(FONT_UI, 9), bg=CARD, fg=FG).pack(anchor="w")
        ent = _entry(wrap, width=20)
        if cur_override is not None:
            ent.insert(0, str(cur_override))
        ent.pack(fill=tk.X, ipady=5, pady=(4, 10))

        var_reset = tk.BooleanVar(value=False)
        tk.Checkbutton(
            wrap,
            text="同时将本月已用次数清零",
            variable=var_reset,
            bg=CARD,
            fg=FG,
            activebackground=CARD,
            selectcolor=CARD,
            font=(FONT_UI, 9),
        ).pack(anchor="w")

        def _apply() -> None:
            raw = ent.get().strip()
            next_limit: int | None
            if not raw:
                next_limit = None
            else:
                try:
                    next_limit = int(raw)
                    if next_limit < 0 or next_limit > 10000:
                        raise ValueError()
                except ValueError:
                    messagebox.showwarning("输入无效", "请输入 0 ~ 10000 的整数，或留空跟随默认。", parent=dlg)
                    return
            with sync_app.get_db() as db:
                db.execute("UPDATE users SET ai_monthly_limit = ? WHERE id = ?", (next_limit, uid))
                if var_reset.get():
                    db.execute(
                        "DELETE FROM ai_usage_monthly WHERE user_id = ? AND month = ?",
                        (uid, cur_month),
                    )
            self._refresh_users()
            self._load_shared_ai_fields()
            dlg.destroy()

        foot = tk.Frame(wrap, bg=CARD)
        foot.pack(fill=tk.X, pady=(12, 0))
        ShadcnButton(foot, "保存", _apply, variant="primary", padx=16, pady=5).pack(side=tk.RIGHT)
        ShadcnButton(foot, "取消", dlg.destroy, variant="outline", padx=12, pady=5).pack(side=tk.RIGHT, padx=(0, 8))

    def toggle_selected_user(self) -> None:
        sel = self.tree.selection()
        if not sel:
            return
        vals = self.tree.item(sel[0], "values")
        uid = int(vals[0])
        is_disabled = vals[3] == "已冻结"
        with sync_app.get_db() as db:
            row = db.execute("SELECT token_version FROM users WHERE id = ?", (uid,)).fetchone()
            if not row:
                return
            next_disabled = 0 if is_disabled else 1
            next_tv = int(row["token_version"]) + (1 if next_disabled else 0)
            db.execute("UPDATE users SET is_disabled = ?, token_version = ? WHERE id = ?", (next_disabled, next_tv, uid))
        self._refresh_users()

    def delete_selected_user(self) -> None:
        sel = self.tree.selection()
        if not sel:
            return
        vals = self.tree.item(sel[0], "values")
        uid, email = int(vals[0]), vals[1]
        if not messagebox.askyesno("确认删除", f"确定永久删除账号 {email} 及其全部云端加密快照吗？"):
            return
        with sync_app.get_db() as db:
            db.execute("DELETE FROM users WHERE id = ?", (uid,))
            db.execute("DELETE FROM email_codes WHERE email = ?", (email,))
        self._refresh_users()
        self._refresh_status()

    # --- Logs ---

    def _refresh_logs(self) -> None:
        if not self.settings.log_file.exists():
            return
        try:
            lines = self.settings.log_file.read_text(encoding="utf-8", errors="replace").splitlines()[-160:]
            text = "\n".join(lines)
            if text != self._last_log_text:
                self._last_log_text = text
                self.txt_logs.delete("1.0", tk.END)
                self.txt_logs.insert(tk.END, text)
                self.txt_logs.see(tk.END)
        except Exception:
            pass

    def _on_close(self) -> None:
        self._closing = True
        if self.proc is not None and self.proc.poll() is None:
            leave = messagebox.askyesno(
                "关闭控制面板",
                "云同步服务端正在后台运行。\n\n选择「是」：关闭界面但保持服务端继续在后台运行\n选择「否」：同时停止服务端并退出",
            )
            if not leave:
                try:
                    self.proc.terminate()
                except Exception:
                    pass
        self.destroy()


if __name__ == "__main__":
    try:
        app_gui = ServerGuiApp()
        app_gui.mainloop()
    except Exception:
        import traceback

        err = traceback.format_exc()
        try:
            log_dir = BASE_DIR / "data" / "logs"
            log_dir.mkdir(parents=True, exist_ok=True)
            (log_dir / "gui_error.log").write_text(err, encoding="utf-8")
        except Exception:
            pass
        if os.name == "nt":
            try:
                import ctypes

                ctypes.windll.user32.MessageBoxW(
                    0,
                    f"FreeMyFinance GUI failed to start:\n\n{err[-1200:]}\n\nLog: data\\logs\\gui_error.log",
                    "FreeMyFinance GUI Error",
                    0x10,
                )
            except Exception:
                pass
        raise
