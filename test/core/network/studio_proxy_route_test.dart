import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/network/nai_auth_transport.dart';
import 'package:nai_launcher/presentation/providers/proxy_settings_provider.dart';

void main() {
  test('login and generation adapters follow the configured proxy', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => proxy.close(force: true));
    addTearDown(() => local.close(force: true));
    proxy.listen((request) {
      expect(request.uri.host, 'models.invalid');
      request.response.write('proxy');
      request.response.close();
    });
    local.listen((request) {
      request.response.write('direct');
      request.response.close();
    });
    final proxySetting = StateProvider<String?>(
      (_) => '127.0.0.1:${proxy.port}',
    );
    final container = ProviderContainer(
      overrides: [
        currentProxyAddressProvider.overrideWith(
          (ref) => ref.watch(proxySetting),
        ),
      ],
    );
    addTearDown(container.dispose);
    final transport = NaiAuthTransport(
      resolveProxy: () => container.read(proxySetting),
    );
    addTearDown(transport.close);
    // The login path exercises the normal HTTP stack without auth storage or a
    // generation request. Restart the image client through its proxy dependency.
    const remote = 'http://models.invalid/user/login';
    final direct = 'http://127.0.0.1:${local.port}/user/login';
    final previous = container.read(imageGenerationDioClientProvider);
    addTearDown(previous.close);
    expect((await previous.get<String>(remote)).data, 'proxy');
    expect(
      (await transport.send(null, (dio) => dio.get<String>(remote))).data,
      'proxy',
    );
    container.read(proxySetting.notifier).state = null;
    final current = container.read(imageGenerationDioClientProvider);
    addTearDown(current.close);
    expect((await current.get<String>(direct)).data, 'direct');
    expect(
      (await transport.send(null, (dio) => dio.get<String>(direct))).data,
      'direct',
    );
  });
}
