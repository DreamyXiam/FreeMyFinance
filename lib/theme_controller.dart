import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'be_ui.dart';
import 'launcher_icon_switcher.dart';

const themeModePreferenceKey = 'app_theme_mode';
const themeSkinPreferenceKey = 'app_theme_skin';

ThemeMode parseThemeMode(String? stored) => switch (stored) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

class ThemeController extends ChangeNotifier {
  ThemeMode mode = ThemeMode.system;
  BeSkin skin = BeSkin.mint;
  int launcherIconIndex = 1;

  Future<void> initialize() => reloadFromPreferences();

  Future<void> reloadFromPreferences({bool applyNativeIcon = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final nextMode = parseThemeMode(prefs.getString(themeModePreferenceKey));
      final nextSkin = BeSkin.fromKey(prefs.getString(themeSkinPreferenceKey));
      final storedPrefIcon = prefs.getInt('launcher_icon_index_v1');
      final nextIcon = applyNativeIcon && storedPrefIcon != null
          ? storedPrefIcon.clamp(1, 4)
          : await LauncherIconSwitcher.currentIconIndex();
      if (applyNativeIcon &&
          storedPrefIcon != null &&
          nextIcon != launcherIconIndex) {
        await LauncherIconSwitcher.setIconIndex(nextIcon);
      }
      if (nextMode != mode ||
          nextSkin != skin ||
          nextIcon != launcherIconIndex) {
        mode = nextMode;
        skin = nextSkin;
        launcherIconIndex = nextIcon;
        notifyListeners();
      }
    } catch (_) {
      // Keep defaults if preferences are unavailable.
    }
  }

  Future<void> setMode(ThemeMode next) async {
    if (next == mode) return;
    mode = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(themeModePreferenceKey, next.name);
    } catch (_) {
      // Ignore persistence errors; in-memory theme stays updated.
    }
  }

  Future<void> setSkin(BeSkin next) async {
    if (next == skin) return;
    skin = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(themeSkinPreferenceKey, next.key);
    } catch (_) {
      // Ignore persistence errors.
    }
  }

  Future<void> setLauncherIcon(int index) async {
    await LauncherIconSwitcher.setIconIndex(index);
    if (launcherIconIndex != index) {
      launcherIconIndex = index;
      notifyListeners();
    }
  }
}

class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()!.notifier!;

  static ThemeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()?.notifier;
}

class ThemeSettingsPage extends StatefulWidget {
  final ThemeController controller;
  const ThemeSettingsPage({super.key, required this.controller});

  @override
  State<ThemeSettingsPage> createState() => _ThemeSettingsPageState();
}

class _ThemeSettingsPageState extends State<ThemeSettingsPage> {
  bool _switchingIcon = false;

  Future<void> _selectIcon(int index) async {
    if (_switchingIcon || widget.controller.launcherIconIndex == index) return;
    setState(() => _switchingIcon = true);
    try {
      await widget.controller.setLauncherIcon(index);
      if (mounted) {
        final opt = LauncherIconSwitcher.optionFor(index);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              LauncherIconSwitcher.isSupported
                  ? '已切换桌面图标为「${opt.title}」（返回桌面稍等片刻即可刷新）'
                  : '已切换应用内图标为「${opt.title}」',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('切换桌面图标失败，请稍后重试')));
      }
    } finally {
      if (mounted) setState(() => _switchingIcon = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = BeColors.of(context);
        return Scaffold(
          appBar: AppBar(title: const Text('外观、主题与桌面图标')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
            children: [
              Text(
                '深浅外观模式',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '默认自动跟随系统深色/浅色模式切换。',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              Material(
                color: c.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: c.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: RadioGroup<ThemeMode>(
                  groupValue: widget.controller.mode,
                  onChanged: (value) {
                    if (value != null) widget.controller.setMode(value);
                  },
                  child: const Column(
                    children: [
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.system,
                        title: Text('跟随系统（默认）'),
                        subtitle: Text('自动适配系统深色或浅色外观'),
                      ),
                      Divider(height: 1),
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.light,
                        title: Text('浅色模式'),
                        subtitle: Text('始终使用明亮清爽外观'),
                      ),
                      Divider(height: 1),
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.dark,
                        title: Text('深色模式'),
                        subtitle: Text('低眩光暗色外观，夜间更舒适'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 26),
              Text(
                '主题配色皮肤',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '自由切换清爽薄荷、多巴胺珊瑚、星夜紫等年轻化配色。',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              Material(
                color: c.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: c.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < BeSkin.values.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _SkinRow(
                        skin: BeSkin.values[i],
                        selected: widget.controller.skin == BeSkin.values[i],
                        onTap: () => widget.controller.setSkin(BeSkin.values[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 26),
              Text(
                '桌面图标切换（#39C5BB 系列）',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '内置 4 款 #39C5BB 纯色背景 3D 图标，点击即可免费更换手机桌面图标。',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: LauncherIconSwitcher.options.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.04,
                ),
                itemBuilder: (context, i) {
                  final opt = LauncherIconSwitcher.options[i];
                  final selected =
                      widget.controller.launcherIconIndex == opt.index;
                  return Material(
                    color: c.card,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: selected ? c.accent : c.border,
                        width: selected ? 2.0 : 1.0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('launcher-icon-${opt.index}'),
                      onTap: _switchingIcon
                          ? null
                          : () => _selectIcon(opt.index),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 68,
                                  height: 68,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(
                                          0xFF39C5BB,
                                        ).withValues(alpha: 0.28),
                                        blurRadius: 12,
                                        offset: const Offset(0, 5),
                                      ),
                                    ],
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Image.asset(
                                    opt.assetPath,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                if (selected)
                                  Positioned(
                                    right: -6,
                                    top: -6,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: c.accent,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.check_rounded,
                                        size: 13,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              opt.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: selected ? c.accent : c.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              selected ? '当前使用中' : '点击切换',
                              style: TextStyle(
                                fontSize: 11,
                                color: selected ? c.accent : c.muted,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SkinRow extends StatelessWidget {
  final BeSkin skin;
  final bool selected;
  final VoidCallback onTap;

  const _SkinRow({
    required this.skin,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: skin.preview,
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.7),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: skin.preview.withValues(alpha: 0.35),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: selected
            ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
            : null,
      ),
      title: Text(
        skin.title,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: selected ? c.accent : c.ink,
        ),
      ),
      subtitle: Text(
        skin.subtitle,
        style: TextStyle(fontSize: 12, color: c.muted),
      ),
      trailing: selected
          ? Icon(Icons.check_circle_rounded, color: c.accent)
          : Icon(Icons.circle_outlined, color: c.border),
    );
  }
}
