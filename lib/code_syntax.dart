import 'package:flutter/material.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/c.dart';
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/csharp.dart';
import 'package:re_highlight/languages/css.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/go.dart';
import 'package:re_highlight/languages/ini.dart';
import 'package:re_highlight/languages/java.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/kotlin.dart';
import 'package:re_highlight/languages/lua.dart';
import 'package:re_highlight/languages/markdown.dart';
import 'package:re_highlight/languages/php.dart';
import 'package:re_highlight/languages/powershell.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/ruby.dart';
import 'package:re_highlight/languages/rust.dart';
import 'package:re_highlight/languages/sql.dart';
import 'package:re_highlight/languages/swift.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

final _languages = <String, Mode Function()>{
  'dart': () => langDart,
  'python': () => langPython,
  'javascript': () => langJavascript,
  'typescript': () => langTypescript,
  'xml': () => langXml,
  'css': () => langCss,
  'json': () => langJson,
  'kotlin': () => langKotlin,
  'java': () => langJava,
  'c': () => langC,
  'cpp': () => langCpp,
  'csharp': () => langCsharp,
  'go': () => langGo,
  'rust': () => langRust,
  'sql': () => langSql,
  'yaml': () => langYaml,
  'bash': () => langBash,
  'powershell': () => langPowershell,
  'swift': () => langSwift,
  'ruby': () => langRuby,
  'php': () => langPhp,
  'markdown': () => langMarkdown,
  'lua': () => langLua,
  'ini': () => langIni,
};
final _parser = Highlight();
final _loaded = <String>{};

String codeLanguage(String hint, String source) {
  final ext = hint.toLowerCase().trim().split('.').last;
  final lang = switch (ext) {
    'sh' || 'shell' || 'zsh' => 'bash',
    'ps1' || 'pwsh' => 'powershell',
    'py' => 'python',
    'kt' || 'kts' => 'kotlin',
    'cs' || 'c#' => 'csharp',
    'cc' || 'h' || 'hpp' || 'c++' => 'cpp',
    'md' => 'markdown',
    'ts' || 'tsx' => 'typescript',
    'js' || 'jsx' || 'mjs' || 'cjs' => 'javascript',
    'rs' => 'rust',
    'rb' => 'ruby',
    'yml' => 'yaml',
    'html' || 'svg' || 'vue' => 'xml',
    'jsonc' => 'json',
    'toml' => 'ini',
    'patch' => 'diff',
    _ => ext,
  };
  if (_languages.containsKey(lang) || lang == 'diff') return lang;
  final sample = source.substring(0, source.length.clamp(0, 2048)).trimLeft();
  if (sample.startsWith('@@ ') ||
      sample.startsWith('diff --git') ||
      sample.startsWith('*** Begin Patch')) {
    return 'diff';
  }
  if (RegExp(r'^\s*[\[{]\s*["{]').hasMatch(sample)) return 'json';
  if (RegExp(
    r'\b(BuildContext|StatelessWidget|StatefulWidget|Widget build|Future<|final \w+ = await|List<String>)|package:flutter/',
  ).hasMatch(sample)) {
    return 'dart';
  }
  if (RegExp(
    r'(^|\n)\s*(def |from \w+ import |import os\b)',
  ).hasMatch(sample)) {
    return 'python';
  }
  if (sample.contains(r'$env:') || sample.contains('Get-Content')) {
    return 'powershell';
  }
  if (RegExp(r'\b(const|let|function|export|var)\s+\w+').hasMatch(sample)) {
    return 'javascript';
  }
  return 'text';
}

class _Lines implements HighlightRenderer {
  _Lines(this.dark, this.dart);
  final bool dark, dart;
  static final _identifiers = RegExp(
    r'\b(?:[A-Z]\w*|[a-z_]\w*(?=\s*(?:<\w+>)?\())\b',
  );
  final rows = <List<TextSpan>>[[]];
  final _stack = <TextStyle?>[];
  @override
  void openNode(DataNode node) {
    final scope = node.scope?.split('.').first;
    _stack.add(
      scope == 'comment'
          ? TextStyle(
              color: dark ? const Color(0xffa6a39c) : const Color(0xff68665e),
            )
          : (dark ? atomOneDarkTheme : atomOneLightTheme)[scope] ??
                _stack.lastOrNull,
    );
  }

  @override
  void closeNode(DataNode node) => _stack.removeLast();
  @override
  void addText(String text) {
    for (final (i, chunk) in text.split('\n').indexed) {
      if (i > 0) rows.add([]);
      if (dart && _stack.lastOrNull == null && chunk.isNotEmpty) {
        var start = 0;
        for (final token in _identifiers.allMatches(chunk)) {
          if (token.start > start) {
            rows.last.add(TextSpan(text: chunk.substring(start, token.start)));
          }
          final name = token[0]!;
          final isType = name[0].toUpperCase() == name[0] && name[0] != '_';
          rows.last.add(
            TextSpan(
              text: name,
              style: TextStyle(
                color: isType
                    ? (dark ? const Color(0xffe9c17e) : const Color(0xff885708))
                    : (dark
                          ? const Color(0xff7ebbe8)
                          : const Color(0xff135996)),
              ),
            ),
          );
          start = token.end;
        }
        if (start < chunk.length) {
          rows.last.add(TextSpan(text: chunk.substring(start)));
        }
      } else if (chunk.isNotEmpty) {
        rows.last.add(TextSpan(text: chunk, style: _stack.lastOrNull));
      }
    }
  }
}

// Parse only visible batches. Avoid running grammars on minified bundles.
List<List<TextSpan>> highlightLines(
  List<String> lines,
  String language,
  bool dark,
) {
  final grammar = _languages[language];
  if (grammar == null || lines.any((line) => line.length > 2000)) {
    return const [];
  }
  try {
    if (_loaded.add(language)) _parser.registerLanguage(language, grammar());
    final renderer = _Lines(dark, language == 'dart');
    _parser
        .highlight(code: lines.join('\n'), language: language)
        .render(renderer);
    if (renderer.rows.length == lines.length) return renderer.rows;
  } on Exception {
    /* Keep the original text for unsupported syntax. */
  }
  return const [];
}
