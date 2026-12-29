typedef Json = Map<String, dynamic>;

Json jsonMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

Object? dataOf(Object? value) =>
    value is Map && value.containsKey('data') ? value['data'] : value;

List<Json> rowsOf(Object? value) =>
    value is List ? value.whereType<Map>().map(jsonMap).toList() : <Json>[];

String str(Object? value, [String fallback = '']) =>
    value is String && value.isNotEmpty ? value : fallback;

int millis(Object? value) => value is num
    ? value.toInt()
    : DateTime.tryParse(str(value))?.millisecondsSinceEpoch ?? 0;

String? nextCursor(Object? response) {
  final page = jsonMap(response);
  final cursor = page['cursor'];
  final token = str(
    jsonMap(cursor)['next'],
    str(page['nextCursor'], str(cursor)),
  );
  return token.isEmpty ? null : token;
}

String directoryOf(Json value, [String fallback = '']) => str(
  value['directory'],
  str(jsonMap(value['location'])['directory'], fallback),
);

Json normalizeSession(Json raw) {
  final time = jsonMap(raw['time']);
  final metadata = jsonMap(jsonMap(raw['metadata'])['openchamber']);
  final linkedParent =
      ({
        'workflow-agent',
        if (metadata['remoteOwner'] == null) 'operator-child',
      }.contains(metadata['kind']))
      ? metadata['parentID']
      : null;
  return {
    ...raw,
    'id': str(raw['id']),
    'title': str(raw['title'], '新会话'),
    'directory': directoryOf(raw),
    'parentID': raw['parentID'] ?? linkedParent,
    'time': {
      ...time,
      'created': millis(time['created']),
      'updated': millis(time['updated'] ?? time['created']),
    },
  };
}

Json normalizeProject(Json raw, {String nodeId = ''}) {
  // A machine project has a display path and a separate routable directory.
  final path = nodeId.isEmpty
      ? str(
          raw['path'],
          str(raw['canonical'], str(raw['worktree'], directoryOf(raw))),
        )
      : directoryOf(raw);
  final segments = path
      .split(RegExp(r'[/\\]+'))
      .where((part) => part.isNotEmpty);
  return {
    ...raw,
    'path': path,
    'label': str(
      raw['label'],
      str(raw['name'], segments.isEmpty ? path : segments.last),
    ),
    if (nodeId.isNotEmpty) 'nodeId': nodeId,
  };
}

Json normalizeModel(
  Json raw, {
  String providerId = '',
  String providerName = '',
}) {
  final provider = str(raw['providerID'], str(raw['providerId'], providerId));
  final id = str(raw['id'], str(raw['modelID']));
  final wireVariants = raw['variants'];
  final Set<String> variants = {
    if (wireVariants is Map) ...wireVariants.keys.map((key) => key.toString()),
    if (wireVariants is List)
      ...wireVariants.map(
        (item) => item is String ? item : str(jsonMap(item)['id']),
      ),
  }..remove('');
  return {
    'id': id,
    'name': str(raw['name'], id),
    'providerId': provider,
    'providerName': str(raw['providerName'], str(providerName, provider)),
    'variants': variants.toList(),
  };
}

Json normalizeAgent(Json raw) => {
  'id': str(raw['id'], str(raw['name'])),
  'name': str(raw['name'], str(raw['id'])),
  'description': str(raw['description']),
  if (raw['model'] is Map) 'model': jsonMap(raw['model']),
};

Json normalizeTool(Json item) {
  final state = jsonMap(item['state']);
  final time = jsonMap(item['time']);
  final files = rowsOf(state['content']);
  return {
    ...item,
    'type': 'tool',
    'callID': str(item['callID'], str(item['id'])),
    'tool': str(item['tool'], str(item['name'])),
    'state': {
      ...state,
      if (state['status'] == 'streaming') 'status': 'pending',
      if (state['status'] == 'streaming') 'raw': state['input'],
      if (files.isNotEmpty)
        'output': files
            .where((item) => item['type'] == 'text')
            .map((item) => str(item['text']))
            .join('\n'),
      if (files.any((item) => item['type'] == 'file'))
        'attachments': files
            .where((item) => item['type'] == 'file')
            .map(normalizeFile)
            .toList(),
      if (time.isNotEmpty && !state.containsKey('time'))
        'time': {
          'start': time['ran'] ?? time['created'],
          'end': time['completed'],
        },
    },
  };
}

Json normalizeFile(Json raw) {
  final source = jsonMap(raw['source']);
  final mime = str(raw['mime'], 'application/octet-stream');
  final inline = str(raw['data'], str(source['data']));
  return {
    ...raw,
    'type': 'file',
    'mime': mime,
    'filename': str(raw['filename'], str(raw['name'])),
    'url': str(
      raw['url'],
      str(
        raw['uri'],
        str(source['uri'], inline.isEmpty ? '' : 'data:$mime;base64,$inline'),
      ),
    ),
  };
}

Json? normalizeMessage(Json raw, String sessionId) {
  final oldInfo = jsonMap(raw['info']);
  final source = oldInfo.isEmpty ? raw : oldInfo;
  final id = str(source['id']);
  if (id.isEmpty) return null;
  final role = str(source['role'], str(source['type']));
  final model = jsonMap(source['model']);
  final info =
      <String, dynamic>{
        ...source,
        'id': id,
        'role': role,
        'sessionID': str(source['sessionID'], sessionId),
        'time': jsonMap(source['time']),
        if (model.isNotEmpty)
          'providerID': model['providerID'] ?? model['providerId'],
        if (model.isNotEmpty) 'modelID': model['id'] ?? model['modelID'],
        if (model.isNotEmpty) 'variant': model['variant'],
      }..removeWhere(
        (key, _) =>
            const {'parts', 'content', 'files', 'credentialID'}.contains(key),
      );

  final parts = <Json>[];
  void add(Json piece, String fallbackId) => parts.add({
    ...piece,
    'id': str(piece['id'], fallbackId),
    'messageID': id,
    'sessionID': sessionId,
  });

  if (raw['parts'] is List) {
    for (final part in rowsOf(raw['parts'])) {
      add(part, '$id:${str(part['type'])}:${parts.length}');
    }
  } else if (source['content'] is List) {
    final ordinals = <String, int>{};
    for (final item in rowsOf(source['content'])) {
      final kind = str(item['type']);
      final ordinal = ordinals.update(
        kind,
        (value) => value + 1,
        ifAbsent: () => 0,
      );
      add(kind == 'tool' ? normalizeTool(item) : item, '$id:$kind:$ordinal');
    }
  } else {
    final text = str(source['text']);
    if (text.isNotEmpty) add({'type': 'text', 'text': text}, '$id:text:0');
    final files = rowsOf(source['files']);
    for (var index = 0; index < files.length; index++) {
      add(normalizeFile(files[index]), '$id:file:$index');
    }
  }
  return {'info': info, 'parts': parts};
}

Json? normalizePermission(Json raw, String directory) {
  if (str(raw['id']).isEmpty) return null;
  return {
    ...raw,
    'permission': str(raw['permission'], str(raw['action'])),
    'patterns': raw['patterns'] ?? raw['resources'] ?? <String>[],
    'directory': directoryOf(raw, directory),
  };
}

Json? normalizeQuestion(Json raw, String directory, {required bool form}) {
  if (str(raw['id']).isEmpty) return null;
  if (!form) return {...raw, 'directory': directoryOf(raw, directory)};
  final fields = rowsOf(raw['fields']);
  if (fields.isEmpty ||
      fields.any(
        (field) =>
            field['hidden'] == true ||
            (field['when'] is List && (field['when'] as List).isNotEmpty) ||
            !const {
              'string',
              'multiselect',
              'boolean',
              'number',
              'integer',
            }.contains(field['type']) ||
            str(field['key']).isEmpty,
      )) {
    return null; // Never send a shortened or opaque form as a complete answer.
  }
  return {
    ...raw,
    'directory': directoryOf(raw, directory),
    'form': true,
    'questions': [
      for (final field in fields)
        {
          'header': str(field['title'], str(raw['title'])),
          'question': str(
            field['description'],
            str(field['title'], str(raw['title'], str(field['key']))),
          ),
          'multiple': field['type'] == 'multiselect',
          'custom':
              field['custom'] == true ||
              !field.containsKey('options') && field['type'] != 'boolean',
          'options': field['type'] == 'boolean'
              ? [
                  {'label': '是', 'value': 'true'},
                  {'label': '否', 'value': 'false'},
                ]
              : [
                  for (final option in rowsOf(field['options']))
                    {
                      ...option,
                      'label': str(option['label'], str(option['value'])),
                    },
                ],
        },
    ],
  };
}

Json answerForm(Json request, List<List<String>> answers) {
  final fields = rowsOf(request['fields']);
  if (answers.length > fields.length) throw const FormatException('答案数量不符');
  final result = <String, dynamic>{};
  for (var index = 0; index < fields.length; index++) {
    final field = fields[index];
    final members = index < answers.length ? answers[index] : <String>[];
    final key = str(field['key']);
    final kind = str(field['type']);
    final options = rowsOf(field['options']);
    String valueOf(String answer) {
      for (final option in options) {
        if (option['value'] == answer || option['label'] == answer) {
          return str(option['value']);
        }
      }
      return answer;
    }

    if (kind == 'multiselect') {
      if (members.isNotEmpty || field['required'] == true) {
        result[key] = members.map(valueOf).toList();
      }
      continue;
    }
    if (members.isEmpty) {
      if (field['required'] == true) throw const FormatException('请填写必答项');
      continue;
    }
    if (members.length != 1) throw const FormatException('该题只接受一个答案');
    final value = valueOf(members.single);
    result[key] = switch (kind) {
      'boolean' => switch (value.toLowerCase()) {
        'true' || '是' => true,
        'false' || '否' => false,
        _ => throw const FormatException('请选择是或否'),
      },
      'number' => num.tryParse(value) ?? (throw const FormatException('请输入数字')),
      'integer' =>
        int.tryParse(value) ?? (throw const FormatException('请输入整数')),
      _ => value,
    };
    if (result[key] case final num number when !number.isFinite) {
      throw const FormatException('请输入有限数字');
    }
  }
  return result;
}
