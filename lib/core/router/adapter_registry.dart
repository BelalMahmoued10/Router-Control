import 'huawei/dg8045_adapter.dart';
import 'huawei/hg8145v5_adapter.dart';
import 'models.dart';
import 'router_adapter.dart';

typedef AdapterFactory = RouterAdapter Function(RouterProfile profile, String password);

/// Supported router models. Adding a model = one adapter class + one entry here.
class AdapterRegistry {
  AdapterRegistry._();

  static final Map<String, ({String label, String defaultUrl, AdapterFactory create})> models = {
    HuaweiHG8145V5Adapter.modelId: (
      label: HuaweiHG8145V5Adapter.modelLabel,
      defaultUrl: HuaweiHG8145V5Adapter.defaultUrl,
      create: HuaweiHG8145V5Adapter.new,
    ),
    HuaweiDG8045Adapter.modelId: (
      label: HuaweiDG8045Adapter.modelLabel,
      defaultUrl: HuaweiDG8045Adapter.defaultUrl,
      create: HuaweiDG8045Adapter.new,
    ),
  };

  static RouterAdapter create(RouterProfile profile, String password) {
    final m = models[profile.model];
    if (m == null) throw RouterUnsupportedException('Unsupported router model: ${profile.model}');
    return m.create(profile, password);
  }
}
