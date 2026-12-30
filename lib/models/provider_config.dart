enum ProviderProtocol { openAiCompatible, anthropic }

const Object _unset = Object();

class ProviderConfig {
  const ProviderConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.protocol,
    required this.models,
    this.slot,
    this.allowInsecureHttp = false,
    this.activeModel,
    this.maxOutputTokens,
    this.contextWindow,
  });

  final String? slot;
  String get credential => slot ?? id;
  final String id;
  final String name;
  final String baseUrl;
  final ProviderProtocol protocol;
  final List<String> models;
  final bool allowInsecureHttp;
  final String? activeModel;

  final int? maxOutputTokens;

  final int? contextWindow;

  ProviderConfig copyWith({
    String? name,
    String? baseUrl,
    ProviderProtocol? protocol,
    List<String>? models,
    bool? allowInsecureHttp,
    String? activeModel,
    bool clearActiveModel = false,
    Object? maxOutputTokens = _unset,
    Object? contextWindow = _unset,
  }) =>
      ProviderConfig(
        id: id,
        slot: slot,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        protocol: protocol ?? this.protocol,
        models: models ?? this.models,
        allowInsecureHttp: allowInsecureHttp ?? this.allowInsecureHttp,
        activeModel: clearActiveModel ? null : (activeModel ?? this.activeModel),
        maxOutputTokens: identical(maxOutputTokens, _unset) ? this.maxOutputTokens : maxOutputTokens as int?,
        contextWindow: identical(contextWindow, _unset) ? this.contextWindow : contextWindow as int?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (slot != null) 'slot': slot,
        'name': name,
        'baseUrl': baseUrl,
        'protocol': protocol.name,
        'models': models,
        'allowInsecureHttp': allowInsecureHttp,
        if (activeModel != null) 'activeModel': activeModel,
        if (maxOutputTokens != null) 'maxOutputTokens': maxOutputTokens,
        if (contextWindow != null) 'contextWindow': contextWindow,
      };

  factory ProviderConfig.fromJson(Map<String, dynamic> json) => ProviderConfig(
        slot: json['slot'] as String?,
        id: json['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: json['name'] as String? ?? 'Provider',
        baseUrl: json['baseUrl'] as String? ?? '',
        protocol: ProviderProtocol.values.firstWhere(
          (value) => value.name == json['protocol'],
          orElse: () => ProviderProtocol.openAiCompatible,
        ),
        models: (json['models'] as List<dynamic>? ?? const []).whereType<String>().toList(),
        allowInsecureHttp: json['allowInsecureHttp'] as bool? ?? false,
        activeModel: json['activeModel'] as String?,
        maxOutputTokens: (json['maxOutputTokens'] as num?)?.toInt(),
        contextWindow: (json['contextWindow'] as num?)?.toInt(),
      );
}
