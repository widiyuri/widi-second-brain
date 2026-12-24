import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

class AiMessage {
  const AiMessage(this.role, this.content);
  final String role; // system | user | assistant
  final String content;
  Map<String, String> toJson() => {'role': role, 'content': content};
}

class AiUsage {
  const AiUsage({this.cacheHit = 0, this.cacheMiss = 0, this.output = 0});
  final int cacheHit, cacheMiss, output;
  int get input => cacheHit + cacheMiss;
  static AiUsage fromJson(Map<String, dynamic>? u) {
    if (u == null) return const AiUsage();
    final prompt = (u['prompt_tokens'] as num?)?.toInt() ?? 0;
    final hit = (u['prompt_cache_hit_tokens'] as num?)?.toInt() ?? 0;
    final miss = (u['prompt_cache_miss_tokens'] as num?)?.toInt() ?? (prompt - hit);
    return AiUsage(cacheHit: hit, cacheMiss: miss, output: (u['completion_tokens'] as num?)?.toInt() ?? 0);
  }
}

/// One streamed piece of an answer.
class AiChunk {
  const AiChunk({this.content = '', this.reasoning = '', this.usage, this.finishReason});
  final String content, reasoning;
  final AiUsage? usage;
  final String? finishReason;
}

class AiException implements Exception {
  AiException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// Supported providers. Both speak the OpenAI-compatible chat API.
const aiProviders = {
  'deepseek': (name: 'DeepSeek', baseUrl: 'https://api.deepseek.com', model: 'deepseek-flash'),
  'gemini': (name: 'Google Gemini', baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai', model: 'gemini-3.8-flash'),
};

class AiConfig {
  const AiConfig({
    required this.apiKey,
    this.provider = 'deepseek',
    this.baseUrl = 'https://api.deepseek.com',
    this.model = 'deepseek-flash',
    this.thinking = false,
    this.temperature = 0.7,
    this.maxTokens = 4096,
    this.timeoutSec = 120,
  });
  final String apiKey, baseUrl, model, provider;
  final bool thinking;
  String get providerName => aiProviders[provider]?.name ?? provider;
  final double temperature;
  final int maxTokens, timeoutSec;
}

/// DeepSeek (api-docs.deepseek.com) or Gemini (ai.google.dev, OpenAI
/// compatibility layer) through the same OpenAI-style chat API.
class AiClient {
  AiClient(this.config, {Dio? dio}) : _dio = dio ?? Dio(), _model = config.model;
  final AiConfig config;
  String _model;

  /// The model actually used (may change after an automatic fallback).
  String get model => _model;
  bool get _gemini => config.provider == 'gemini';
  final Dio _dio;

  String get _base => config.baseUrl.replaceAll(RegExp(r'/+$'), '');

  Options _opts({ResponseType type = ResponseType.json}) => Options(
    headers: {'Authorization': 'Bearer ${config.apiKey}', 'Content-Type': 'application/json'},
    responseType: type,
    sendTimeout: const Duration(seconds: 30),
    receiveTimeout: Duration(seconds: config.timeoutSec),
  );

  Map<String, dynamic> _body(List<AiMessage> messages, {required bool stream, bool json = false, int? maxTokens}) => {
    'model': _model,
    'messages': messages.map((m) => m.toJson()).toList(),
    'stream': stream,
    if (stream) 'stream_options': {'include_usage': true},
    if (!_gemini) 'thinking': {'type': config.thinking ? 'enabled' : 'disabled'},
    // Gemini 3 cannot turn thinking off; "low" keeps it short and cheap.
    if (_gemini) 'reasoning_effort': config.thinking ? 'high' : 'low',
    if (!config.thinking) 'temperature': config.temperature,
    'max_tokens': maxTokens ?? config.maxTokens,
    if (json) 'response_format': {'type': 'json_object'},
  };

  /// Model ids that this key can use. Throws on a bad key.
  Future<List<String>> listModels() async {
    _requireKey();
    try {
      final r = await _dio.get('$_base/models', options: _opts());
      final data = (r.data['data'] as List?) ?? const [];
      final ids = data.map((m) => (m as Map)['id'].toString().replaceFirst('models/', '')).toList()..sort();
      // Gemini also lists embedding, image and audio models; keep chat models.
      return _gemini ? ids.where((i) => i.startsWith('gemini') && !i.contains('embedding') && !i.contains('image') && !i.contains('tts')).toList() : ids;
    } on DioException catch (e) {
      throw _map(e);
    }
  }

  void _requireKey() {
    if (config.apiKey.trim().isEmpty) {
      throw AiException('API key ${config.providerName} belum diisi. Buka Pengaturan > AI untuk mengisinya.');
    }
  }

  /// Called when the server refuses the chosen model (closed to new users,
  /// renamed or retired). Picks another chat model from the key's list.
  Future<bool> _fallbackModel() async {
    try {
      final models = await listModels();
      if (models.isEmpty) return false;
      final pref = _gemini ? ['flash', 'pro'] : ['flash', 'chat', 'pro'];
      for (final p in pref) {
        final m = models.where((x) => x.contains(p) && x != _model && !x.contains('lite') && !x.contains('preview')).toList();
        if (m.isNotEmpty) {
          _model = m.last;
          return true;
        }
      }
      final other = models.where((x) => x != _model).toList();
      if (other.isEmpty) return false;
      _model = other.last;
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _modelRefused(AiException e) => e.status == 404 || ((e.status == 400 || e.status == 403) && e.message.toLowerCase().contains('model'));

  /// Streams an answer. Cancel with [cancel].
  Stream<AiChunk> stream(List<AiMessage> messages, {CancelToken? cancel, int? maxTokens}) async* {
    _requireKey();
    Response<ResponseBody> resp;
    try {
      resp = await _dio.post<ResponseBody>(
        '$_base/chat/completions',
        data: _body(messages, stream: true, maxTokens: maxTokens),
        options: _opts(type: ResponseType.stream),
        cancelToken: cancel,
      );
    } on DioException catch (e) {
      final err = await _mapStream(e);
      if (_modelRefused(err) && await _fallbackModel()) {
        yield* stream(messages, cancel: cancel, maxTokens: maxTokens);
        return;
      }
      throw err;
    }
    final lines = resp.data!.stream.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter());
    try {
      await for (final line in lines) {
        final l = line.trim();
        if (!l.startsWith('data:')) continue;
        final payload = l.substring(5).trim();
        if (payload == '[DONE]') break;
        final Map<String, dynamic> j;
        try {
          j = jsonDecode(payload) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }
        final choices = (j['choices'] as List?) ?? const [];
        String content = '', reasoning = '';
        String? finish;
        if (choices.isNotEmpty) {
          final c = choices.first as Map<String, dynamic>;
          final delta = (c['delta'] as Map?) ?? const {};
          content = (delta['content'] ?? '').toString();
          reasoning = (delta['reasoning_content'] ?? '').toString();
          finish = c['finish_reason']?.toString();
        }
        final usage = j['usage'] is Map ? AiUsage.fromJson((j['usage'] as Map).cast<String, dynamic>()) : null;
        if (content.isNotEmpty || reasoning.isNotEmpty || usage != null || finish != null) {
          yield AiChunk(content: content, reasoning: reasoning, usage: usage, finishReason: finish);
        }
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      throw _map(e);
    }
  }

  /// Non-streaming call. With [json] the model must answer a JSON object.
  Future<({String content, AiUsage usage, String? finishReason})> complete(
    List<AiMessage> messages, {
    bool json = false,
    CancelToken? cancel,
    int? maxTokens,
    bool retried = false,
  }) async {
    _requireKey();
    try {
      return await _complete(messages, json: json, cancel: cancel, maxTokens: maxTokens);
    } on AiException catch (e) {
      if (retried) rethrow;
      if (_modelRefused(e) && await _fallbackModel()) {
        return complete(messages, json: json, cancel: cancel, maxTokens: maxTokens, retried: true);
      }
      // Some providers reject response_format; the prompt still asks for JSON.
      if (json && e.status == 400) {
        return complete(messages, json: false, cancel: cancel, maxTokens: maxTokens, retried: true);
      }
      rethrow;
    }
  }

  Future<({String content, AiUsage usage, String? finishReason})> _complete(
    List<AiMessage> messages, {
    bool json = false,
    CancelToken? cancel,
    int? maxTokens,
  }) async {
    try {
      final r = await _dio.post(
        '$_base/chat/completions',
        data: _body(messages, stream: false, json: json, maxTokens: maxTokens),
        options: _opts(),
        cancelToken: cancel,
      );
      final choice = (r.data['choices'] as List).first as Map;
      final msg = choice['message'] as Map;
      return (
        content: (msg['content'] ?? '').toString(),
        usage: AiUsage.fromJson((r.data['usage'] as Map?)?.cast<String, dynamic>()),
        finishReason: choice['finish_reason']?.toString(),
      );
    } on DioException catch (e) {
      throw _map(e);
    }
  }

  /// Answer that may search the live web.
  /// DeepSeek: built-in server tools deepseek_web_search + deepseek_read_url.
  /// Gemini: native generateContent with Google Search grounding.
  /// Returns the text plus the source links the provider reported.
  Future<ResearchResult> research(List<AiMessage> messages, {CancelToken? cancel}) async {
    _requireKey();
    try {
      return _gemini ? await _geminiResearch(messages, cancel) : await _deepseekResearch(messages, cancel);
    } on DioException catch (e) {
      throw _map(e);
    }
  }

  Future<ResearchResult> _deepseekResearch(List<AiMessage> messages, CancelToken? cancel) async {
    final body = _body(messages, stream: false, maxTokens: 8000)
      ..['tools'] = [
        {'type': 'deepseek_web_search'},
        {'type': 'deepseek_read_url'},
      ];
    final r = await _dio.post('$_base/chat/completions', data: body, options: _opts(), cancelToken: cancel);
    final choice = (r.data['choices'] as List).first as Map;
    final msg = choice['message'] as Map;
    final usageMap = (r.data['usage'] as Map?)?.cast<String, dynamic>();
    final tool = (usageMap?['server_tool_use'] as Map?) ?? const {};
    return ResearchResult(
      content: (msg['content'] ?? '').toString(),
      sources: collectSources(msg['annotations']),
      usage: AiUsage.fromJson(usageMap),
      searches: ((tool['tool_search'] as num?)?.toInt() ?? 0) + ((tool['tool_fetch'] as num?)?.toInt() ?? 0),
    );
  }

  Future<ResearchResult> _geminiResearch(List<AiMessage> messages, CancelToken? cancel) async {
    final system = messages.where((m) => m.role == 'system').map((m) => m.content).join('\n\n');
    final contents = messages
        .where((m) => m.role != 'system')
        .map(
          (m) => {
            'role': m.role == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': m.content},
            ],
          },
        )
        .toList();
    final r = await _dio.post(
      'https://generativelanguage.googleapis.com/v1beta/models/$_model:generateContent',
      data: {
        if (system.isNotEmpty)
          'systemInstruction': {
            'parts': [
              {'text': system},
            ],
          },
        'contents': contents,
        'tools': [
          {'google_search': {}},
        ],
      },
      options: Options(
        headers: {'x-goog-api-key': config.apiKey, 'Content-Type': 'application/json'},
        receiveTimeout: Duration(seconds: config.timeoutSec),
      ),
      cancelToken: cancel,
    );
    final cands = (r.data['candidates'] as List?) ?? const [];
    if (cands.isEmpty) throw AiException('Gemini tidak memberi jawaban untuk riset ini.');
    final cand = cands.first as Map;
    final parts = ((cand['content'] as Map?)?['parts'] as List?) ?? const [];
    final text = parts.map((p) => (p as Map)['text'] ?? '').join();
    final gm = (cand['groundingMetadata'] as Map?) ?? const {};
    final sources = <ResearchSource>[];
    for (final c in (gm['groundingChunks'] as List?) ?? const []) {
      final web = (c as Map)['web'] as Map?;
      if (web != null && web['uri'] != null) sources.add(ResearchSource(web['uri'].toString(), (web['title'] ?? '').toString()));
    }
    final um = (r.data['usageMetadata'] as Map?) ?? const {};
    final cached = (um['cachedContentTokenCount'] as num?)?.toInt() ?? 0;
    final prompt = (um['promptTokenCount'] as num?)?.toInt() ?? 0;
    return ResearchResult(
      content: text,
      sources: sources,
      usage: AiUsage(cacheHit: cached, cacheMiss: prompt - cached, output: (um['candidatesTokenCount'] as num?)?.toInt() ?? 0),
      searches: ((gm['webSearchQueries'] as List?) ?? const []).length,
    );
  }

  Future<AiException> _mapStream(DioException e) async {
    // With a stream response the error body is a stream too; read it for a better message.
    final data = e.response?.data;
    if (data is ResponseBody) {
      try {
        final text = await data.stream.cast<List<int>>().transform(utf8.decoder).join();
        return _fromStatus(e.response?.statusCode, text, config.providerName);
      } catch (_) {}
    }
    return _map(e);
  }

  AiException _map(DioException e) => _fromStatusOrType(e, config.providerName);

  static AiException _fromStatusOrType(DioException e, String name) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return AiException('Waktu tunggu habis. Cek internet atau naikkan batas waktu di Pengaturan > AI.');
      case DioExceptionType.connectionError:
        return AiException('Tidak bisa terhubung ke \$name. Pastikan perangkat tersambung ke internet.');
      case DioExceptionType.cancel:
        return AiException('Dibatalkan.');
      default:
        final d = e.response?.data;
        return _fromStatus(e.response?.statusCode, d is String ? d : (d == null ? '' : jsonEncode(d)), name);
    }
  }

  static AiException _fromStatus(int? status, String body, String name) {
    String detail = '';
    try {
      var j = jsonDecode(body);
      if (j is List && j.isNotEmpty) j = j.first; // Gemini can wrap errors in a list
      detail = (j['error']?['message'] ?? '').toString();
    } catch (_) {}
    final msg = switch (status) {
      400 => 'Permintaan ditolak \$name (format atau model tidak valid).',
      401 || 403 => 'API key \$name tidak valid atau tidak punya akses. Cek lagi di Pengaturan > AI.',
      402 => 'Saldo akun \$name habis.',
      404 => 'Model atau alamat tidak ditemukan. Cek Base URL dan pilihan model.',
      422 => 'Parameter permintaan tidak diterima \$name.',
      429 => 'Terlalu banyak permintaan atau kuota \$name habis. Tunggu sebentar lalu coba lagi.',
      500 || 502 || 503 => 'Server \$name sedang gangguan atau sibuk. Coba lagi nanti.',
      _ => 'Gagal menghubungi $name${status == null ? '' : ' (kode $status)'}.',
    };
    return AiException(detail.isEmpty ? msg : '$msg\nDetail: $detail', status: status);
  }
}

/// Pulls the first JSON object out of a model answer (tolerates ``` fences).
Map<String, dynamic>? extractJsonObject(String text) {
  var t = text.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(t);
  if (fence != null) t = fence.group(1)!.trim();
  final start = t.indexOf('{');
  final end = t.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  try {
    final v = jsonDecode(t.substring(start, end + 1));
    return v is Map<String, dynamic> ? v : null;
  } catch (_) {
    return null;
  }
}

class ResearchSource {
  const ResearchSource(this.url, this.title);
  final String url, title;
  Map<String, String> toJson() => {'url': url, 'title': title};
}

class ResearchResult {
  const ResearchResult({required this.content, required this.sources, required this.usage, this.searches = 0});
  final String content;
  final List<ResearchSource> sources;
  final AiUsage usage;
  final int searches;
}

/// Finds every {url, title} pair inside a provider's citation structure.
List<ResearchSource> collectSources(Object? node) {
  final out = <String, ResearchSource>{};
  void walk(Object? n) {
    if (n is Map) {
      final url = n['url'] ?? n['uri'];
      if (url is String && url.startsWith('http')) {
        out.putIfAbsent(url, () => ResearchSource(url, (n['title'] ?? '').toString()));
      }
      n.values.forEach(walk);
    } else if (n is List) {
      n.forEach(walk);
    }
  }

  walk(node);
  return out.values.toList();
}
