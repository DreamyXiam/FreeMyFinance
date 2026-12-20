import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'be_ui.dart';
import 'launcher_icon_switcher.dart';

class PresetAvatarOption {
  final String id;
  final String label;
  final String? assetPath;
  final String? emoji;
  final List<Color> gradient;

  const PresetAvatarOption({
    required this.id,
    required this.label,
    this.assetPath,
    this.emoji,
    this.gradient = const [Color(0xFF39C5BB), Color(0xFF229E95)],
  });

  String get value => 'preset:$id';
}

const List<PresetAvatarOption> presetAvatars = [
  PresetAvatarOption(
    id: 'icon_1',
    label: '磨砂卡夹',
    assetPath: 'assets/icons/app_icon_1.png',
  ),
  PresetAvatarOption(
    id: 'icon_2',
    label: '透明储蓄罐',
    assetPath: 'assets/icons/app_icon_2.png',
  ),
  PresetAvatarOption(
    id: 'icon_3',
    label: '招财猫咪',
    assetPath: 'assets/icons/app_icon_3.png',
  ),
  PresetAvatarOption(
    id: 'icon_4',
    label: '金扣手账',
    assetPath: 'assets/icons/app_icon_4.png',
  ),
  PresetAvatarOption(
    id: 'cat',
    label: '元气橘猫',
    emoji: '🐱',
    gradient: [Color(0xFFFF9A76), Color(0xFFFF6B6B)],
  ),
  PresetAvatarOption(
    id: 'grad',
    label: '校园学霸',
    emoji: '🎓',
    gradient: [Color(0xFF39C5BB), Color(0xFF2563EB)],
  ),
  PresetAvatarOption(
    id: 'tea',
    label: '快乐奶茶',
    emoji: '🧋',
    gradient: [Color(0xFFF6AD55), Color(0xFFDD6B20)],
  ),
  PresetAvatarOption(
    id: 'piggy',
    label: '攒钱达人',
    emoji: '🐷',
    gradient: [Color(0xFFF472B6), Color(0xFFDB2777)],
  ),
  PresetAvatarOption(
    id: 'rocket',
    label: '星际探索',
    emoji: '🚀',
    gradient: [Color(0xFF818CF8), Color(0xFF4F46E5)],
  ),
  PresetAvatarOption(
    id: 'clover',
    label: '幸运四叶草',
    emoji: '🍀',
    gradient: [Color(0xFF34D399), Color(0xFF059669)],
  ),
  PresetAvatarOption(
    id: 'star',
    label: '闪耀星辰',
    emoji: '✨',
    gradient: [Color(0xFFFBBF24), Color(0xFFD97706)],
  ),
  PresetAvatarOption(
    id: 'bolt',
    label: '极速闪电',
    emoji: '⚡',
    gradient: [Color(0xFF38BDF8), Color(0xFF0284C7)],
  ),
];

PresetAvatarOption? findPresetAvatar(String avatarValue) {
  if (!avatarValue.startsWith('preset:')) return null;
  final id = avatarValue.substring('preset:'.length);
  for (final opt in presetAvatars) {
    if (opt.id == id) return opt;
  }
  return null;
}

Uint8List? decodeAvatarDataUri(String avatarValue) {
  if (!avatarValue.startsWith('data:image/')) return null;
  final comma = avatarValue.indexOf(',');
  if (comma < 0 || comma + 1 >= avatarValue.length) return null;
  try {
    return base64Decode(avatarValue.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

Future<String> encodeUserAvatarDataUri(Uint8List rawBytes) async {
  final codec = await ui.instantiateImageCodec(rawBytes);
  ui.Image? src;
  ui.Image? outImg;
  try {
    final frame = await codec.getNextFrame();
    src = frame.image;
    const outSize = 144.0;
    final shortest = math.min(src.width, src.height).toDouble();
    final sx = (src.width - shortest) / 2.0;
    final sy = (src.height - shortest) / 2.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      src,
      Rect.fromLTWH(sx, sy, shortest, shortest),
      const Rect.fromLTWH(0, 0, outSize, outSize),
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    outImg = await picture.toImage(outSize.toInt(), outSize.toInt());
    picture.dispose();

    final byteData = await outImg.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) throw const FormatException('无法编码头像图片');
    final pngBytes = byteData.buffer.asUint8List();
    if (pngBytes.length > 200000) {
      throw const FormatException('头像图片体积过大，请换一张图片');
    }
    return 'data:image/png;base64,${base64Encode(pngBytes)}';
  } finally {
    src?.dispose();
    outImg?.dispose();
    codec.dispose();
  }
}

class UserAvatarView extends StatelessWidget {
  final String avatarValue;
  final String fallbackAssetPath;
  final double size;
  final double borderRadius;
  final bool showEditBadge;
  final VoidCallback? onTap;

  const UserAvatarView({
    super.key,
    required this.avatarValue,
    required this.fallbackAssetPath,
    this.size = 54,
    this.borderRadius = 16,
    this.showEditBadge = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final preset = findPresetAvatar(avatarValue);
    final customBytes = preset == null ? decodeAvatarDataUri(avatarValue) : null;

    Widget inner;
    if (customBytes != null) {
      inner = Image.memory(
        customBytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) =>
            Image.asset(fallbackAssetPath, fit: BoxFit.cover),
      );
    } else if (preset != null && preset.assetPath != null) {
      inner = Image.asset(preset.assetPath!, fit: BoxFit.cover);
    } else if (preset != null && preset.emoji != null) {
      inner = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: preset.gradient,
          ),
        ),
        child: Center(
          child: Text(
            preset.emoji!,
            style: TextStyle(fontSize: size * 0.50),
          ),
        ),
      );
    } else {
      inner = Image.asset(fallbackAssetPath, fit: BoxFit.cover);
    }

    Widget box = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF39C5BB).withValues(alpha: 0.25),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: inner,
    );

    if (showEditBadge) {
      box = Stack(
        clipBehavior: Clip.none,
        children: [
          box,
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: c.accent,
                shape: BoxShape.circle,
                border: Border.all(color: c.card, width: 2),
              ),
              child: const Icon(
                Icons.camera_alt_rounded,
                size: 10.5,
                color: Colors.white,
              ),
            ),
          ),
        ],
      );
    }

    if (onTap == null) return box;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: box,
    );
  }
}

Future<String?> showUserAvatarPickerSheet(
  BuildContext context, {
  required String currentAvatar,
  required int launcherIconIndex,
}) {
  final fallbackAsset =
      LauncherIconSwitcher.optionFor(launcherIconIndex).assetPath;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _AvatarPickerSheet(
      currentAvatar: currentAvatar,
      fallbackAsset: fallbackAsset,
    ),
  );
}

class _AvatarPickerSheet extends StatefulWidget {
  final String currentAvatar;
  final String fallbackAsset;

  const _AvatarPickerSheet({
    required this.currentAvatar,
    required this.fallbackAsset,
  });

  @override
  State<_AvatarPickerSheet> createState() => _AvatarPickerSheetState();
}

class _AvatarPickerSheetState extends State<_AvatarPickerSheet> {
  bool _uploading = false;

  Future<void> _pickCustomPhoto() async {
    if (_uploading) return;
    setState(() => _uploading = true);
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) {
        if (mounted) setState(() => _uploading = false);
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 12 * 1024 * 1024) {
        if (mounted) {
          setState(() => _uploading = false);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('图片超过 12 MB，请选择较小的图片')));
        }
        return;
      }
      final dataUri = await encodeUserAvatarDataUri(bytes);
      if (mounted) Navigator.pop(context, dataUri);
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('读取图片失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                UserAvatarView(
                  avatarValue: widget.currentAvatar,
                  fallbackAssetPath: widget.fallbackAsset,
                  size: 46,
                  borderRadius: 14,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '设置个人头像',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '登录云账号或开启 WebDAV 后，头像将自动跨设备同步',
                        style: TextStyle(fontSize: 12, color: c.muted),
                      ),
                    ],
                  ),
                ),
                if (widget.currentAvatar.isNotEmpty)
                  TextButton(
                    onPressed: () => Navigator.pop(context, ''),
                    child: const Text('跟随桌面图标'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _uploading ? null : _pickCustomPhoto,
                icon: _uploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_library_outlined, size: 19),
                label: Text(_uploading ? '正在裁剪压缩头像...' : '从手机相册上传自定义头像'),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '精选预设头像',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: c.muted,
              ),
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: presetAvatars.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (ctx, idx) {
                final opt = presetAvatars[idx];
                final selected = widget.currentAvatar == opt.value;
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.pop(context, opt.value),
                  child: Container(
                    decoration: BoxDecoration(
                      color: selected ? c.accentSoft : c.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected ? c.accent : c.border,
                        width: selected ? 1.8 : 1,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        UserAvatarView(
                          avatarValue: opt.value,
                          fallbackAssetPath: widget.fallbackAsset,
                          size: 40,
                          borderRadius: 12,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          opt.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: selected ? c.accent : c.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
