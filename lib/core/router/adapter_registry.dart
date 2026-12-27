import 'huawei/hg8145v5_adapter.dart';
import 'models.dart';
import 'router_adapter.dart';

typedef AdapterFactory = RouterAdapter Function(RouterProfile profile, String password);

/// Supported router models. Adding a model = one adapter class + one entry here.
class AdapterRegistry {
  AdapterRegistry._();

  static final Map<String, ({String label, AdapterFactory create})> models = {
    HuaweiHG8145V5Adapter.modelId: (label: HuaweiHG8145V5Adapter.modelLabel, create: HuaweiHG8145V5Adapter.new),
  };

  static RouterAdapter create(RouterProfile profile, String password) {
    final m = models[profile.model];
    if (m == null) throw RouterUnsupportedException('Unsupported router model: ${profile.model}');
    return m.create(profile, password);
  }
}
