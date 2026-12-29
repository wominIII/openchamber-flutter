part of '../conversation.dart';

String _mime(String name) => switch (name.split('.').last.toLowerCase()) {
  'png' => 'image/png',
  'jpg' || 'jpeg' || 'jpe' => 'image/jpeg',
  'gif' => 'image/gif',
  'webp' => 'image/webp',
  'svg' => 'image/svg+xml',
  'heic' || 'heif' => 'image/heic',
  'avif' => 'image/avif',
  'pdf' => 'application/pdf',
  'zip' => 'application/zip',
  'md' || 'mdx' => 'text/markdown',
  'json' => 'application/json',
  'csv' => 'text/csv',
  'html' || 'htm' => 'text/html',
  'xml' => 'application/xml',
  'mp3' => 'audio/mpeg',
  'wav' => 'audio/wav',
  'mp4' => 'video/mp4',
  'mov' => 'video/quicktime',
  'docx' =>
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'pptx' =>
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'txt' ||
  'log' ||
  'ts' ||
  'js' ||
  'tsx' ||
  'jsx' ||
  'py' ||
  'dart' ||
  'sh' ||
  'css' ||
  'yaml' ||
  'toml' ||
  'c' ||
  'cpp' ||
  'rs' ||
  'go' ||
  'java' ||
  'kt' => 'text/plain',
  _ => 'application/octet-stream',
};

Future<List<Json>> _selectFiles({required bool camera}) async {
  final result = <Json>[];
  Future<void> add(String name, Uint8List content, [String? type]) async {
    final mime = type ?? _mime(name);
    final encoded = content.lengthInBytes > 65536
        ? await compute(base64Encode, content)
        : base64Encode(content);
    result.add({
      'type': 'file',
      'mime': mime,
      'filename': name,
      'url': 'data:$mime;base64,$encoded',
    });
  }

  if (camera) {
    final picture = await ImagePicker().pickImage(source: ImageSource.camera);
    if (picture != null) {
      await add(picture.name, await picture.readAsBytes(), picture.mimeType);
    }
  } else {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: false,
    );
    for (final file in picked?.files ?? <PlatformFile>[]) {
      await add(file.name, file.bytes ?? await file.xFile.readAsBytes());
    }
  }
  return result;
}

class _ReferenceField extends StatefulWidget {
  const _ReferenceField();

  @override
  State<_ReferenceField> createState() => _ReferenceFieldState();
}

class _ReferenceFieldState extends State<_ReferenceField> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final valid = RegExp(
      r'^https://github\.com/[^/\s]+/[^/\s]+/(issues|pull)/[0-9]+(?:[/?#]\S*)?$',
    ).hasMatch(_text);
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: tr(context, '粘贴 GitHub 链接', 'Paste a GitHub link'),
              ),
              onChanged: (value) => setState(() => _text = value.trim()),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: valid ? () => Navigator.pop(context, _text) : null,
              child: Text(tr(context, '关联', 'Link')),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentStrip extends StatelessWidget {
  const _AttachmentStrip({required this.files, this.onRemove});
  final List<Json> files;
  final ValueChanged<Json>? onRemove;

  @override
  Widget build(BuildContext context) {
    final editable = onRemove != null;
    return Padding(
      padding: editable
          ? const EdgeInsets.fromLTRB(10, 8, 10, 0)
          : EdgeInsets.zero,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final file in files)
            _FileTile(
              key: ObjectKey(file),
              file: file,
              onRemove: editable ? () => onRemove!(file) : null,
            ),
        ],
      ),
    );
  }
}

Uint8List? _decodeData(String url) {
  try {
    return UriData.parse(url).contentAsBytes();
  } on FormatException {
    return null;
  }
}

class _FileTile extends StatefulWidget {
  const _FileTile({super.key, required this.file, this.onRemove});
  final Json file;
  final VoidCallback? onRemove;

  @override
  State<_FileTile> createState() => _FileTileState();
}

class _FileTileState extends State<_FileTile> {
  String get url => str(widget.file['url'], str(widget.file['uri']));
  String get mime => str(widget.file['mime'], _mime(name));
  String get name => str(
    widget.file['filename'],
    str(widget.file['name'], tr(context, '文件', 'File')),
  );
  bool get isImage => mime.startsWith('image/') && mime != 'image/svg+xml';
  Future<Uint8List?>? _cache;
  Future<Uint8List?> _data() => _cache ??= url.length < 65536
      ? Future.value(_decodeData(url))
      : compute(_decodeData, url);

  @override
  void didUpdateWidget(_FileTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file['url'] != widget.file['url'] ||
        oldWidget.file['uri'] != widget.file['uri']) {
      _cache = null;
    }
  }

  Future<void> _preview() async {
    if (!url.startsWith('data:')) {
      await _openLink(context, url, name);
      return;
    }
    final bytes = await _data();
    if (!mounted) return;
    if (bytes == null) {
      _notice(context, tr(context, '无法读取附件', 'Unable to read attachment'));
      return;
    }
    if (isImage) {
      await showDialog<void>(
        context: context,
        useSafeArea: false,
        builder: (ctx) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      _Tap(
                        label: tr(ctx, '关闭', 'Close'),
                        height: 44,
                        onTap: () => Navigator.pop(ctx),
                        child: const OcIcon('close', color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: InteractiveViewer(
                    maxScale: 6,
                    child: Center(
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            const OcIcon('file-image', color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      final text =
          mime.startsWith('text/') ||
          mime == 'application/json' ||
          mime == 'application/xml';
      final preview = text
          ? utf8.decode(bytes.take(64000).toList(), allowMalformed: true)
          : '';
      await _showDetails(
        context,
        name,
        '$mime · ${bytes.length} B${text ? '\n\n$preview' : ''}${text && bytes.length > 64000 ? '\n…' : ''}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final thumbnail = isImage && url.startsWith('data:');
    final editable = widget.onRemove != null;
    final side = editable ? 58.0 : 142.0;
    final icon = OcIcon(
      isImage
          ? 'file-image'
          : mime == 'application/pdf'
          ? 'file-pdf'
          : 'file',
      size: 16,
      color: c.muted,
    );
    return Material(
      color: c.tile,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _preview,
        child: Stack(
          children: [
            if (thumbnail)
              Semantics(
                label: name,
                image: true,
                child: SizedBox.square(
                  dimension: side,
                  child: FutureBuilder<Uint8List?>(
                    future: _data(),
                    builder: (context, snapshot) {
                      final bytes = snapshot.data;
                      return bytes == null
                          ? Center(child: icon)
                          : Image.memory(
                              bytes,
                              cacheWidth: (side * 3).round(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Center(child: icon),
                            );
                    },
                  ),
                ),
              )
            else
              Container(
                constraints: const BoxConstraints(maxWidth: 220, minHeight: 36),
                padding: EdgeInsets.fromLTRB(8, 6, editable ? 38 : 10, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: c.fg),
                      ),
                    ),
                  ],
                ),
              ),
            if (editable)
              Positioned(
                top: 0,
                right: 0,
                child: _Tap(
                  label: tr(context, '移除附件', 'Remove attachment'),
                  onTap: widget.onRemove,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.bg.withValues(alpha: .85),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: OcIcon('close', size: 14, color: c.fg),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openLink(
  BuildContext context,
  String target,
  String title,
) async {
  final uri = Uri.tryParse(target);
  final web =
      uri != null &&
      (uri.isScheme('https') || uri.isScheme('http')) &&
      uri.host.isNotEmpty;
  final choice = await _pick(context, title, [
    if (web)
      _Choice(
        'open',
        tr(context, '打开链接', 'Open link'),
        icon: 'external-link',
        detail: target,
      ),
    if (target.isNotEmpty)
      _Choice(
        'copy',
        tr(context, '复制链接', 'Copy link'),
        icon: 'file-copy',
        detail: web ? '' : target,
      ),
    if (target.isEmpty)
      _Choice('name', tr(context, '复制文件名', 'Copy filename'), icon: 'file-copy'),
  ]);
  if (choice == null || !context.mounted) return;
  if (choice == 'open' && web) {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on PlatformException {
      // The URL can still be copied on devices without an external browser.
    }
    if (context.mounted) {
      _notice(context, tr(context, '无法打开链接', 'Could not open link'));
    }
  } else {
    await _copy(context, target.isEmpty ? title : target);
  }
}
