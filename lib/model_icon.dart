// Gateways can serve many unrelated families. Match the last path segment
// before consulting the display name or the gateway itself.
const _families = {
  'gpt': 'openai',
  'chatgpt': 'openai',
  'codex': 'openai',
  'o1': 'openai',
  'o3': 'openai',
  'o4': 'openai',
  'claude': 'claude',
  'opus': 'claude',
  'sonnet': 'claude',
  'haiku': 'claude',
  'gemini': 'gemini',
  'gemma': 'gemini',
  'deepseek': 'deepseek',
  'qwen': 'qwen',
  'qwq': 'qwen',
  'kimi': 'kimi',
  'moonshot': 'kimi',
  'glm': 'chatglm',
  'chatglm': 'chatglm',
  'grok': 'grok',
  'mistral': 'mistral',
  'mixtral': 'mistral',
  'codestral': 'mistral',
  'devstral': 'mistral',
  'llama': 'meta',
  'minimax': 'minimax',
  'doubao': 'doubao',
  'seed': 'doubao',
  'sonar': 'perplexity',
  'command-r': 'cohere',
  'spark': 'spark',
  'yi': 'yi',
  'step': 'stepfun',
  'ernie': 'baidu',
  'hunyuan': 'hunyuan',
};
final _family = RegExp(
  '(?:^|[^a-z0-9])(${_families.keys.join('|')})(?=[^a-z]|\$)',
);

String modelIcon(String id, String name, {String fallback = 'ai-agent'}) {
  for (final value in [id.split('/').last, name, id]) {
    final match = _family.firstMatch(value.toLowerCase());
    if (match != null) return 'model:${_families[match[1]]}';
  }
  return fallback;
}
