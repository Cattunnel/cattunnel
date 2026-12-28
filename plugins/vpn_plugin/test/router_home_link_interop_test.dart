import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';

void main() {
  test('decodes real cattunnel-home 0x3250 link with embedded self-signed cert', () {
    // Real link emitted by cattunnel-home (1.6.0) with UTF-8 name, self-signed ECDSA P-256 cert,
    // 2 rendezvous services (separate_service_keys=true / 0x7A=1), and 1 known external address.
    const routerHomeLink =
        'tt://?AAJyUAwT0JzQvtC5INGA0L7Rg9GC0LXRgAEUaG9tZS5jYXR0dW5uZWwubG9jYWwFBGhvbWUGIDcyNzZiOGE2YjAzYmViYjA3MzhjYWY5MGYxZGMzMzM1CQECCEGVMIIBkTCCATigAwIBAgIQZz71IIHlz85JPbun0B4wKjAKBggqhkjOPQQDAjAfMR0wGwYDVQQDDBRob21lLmNhdHR1bm5lbC5sb2NhbDAeFw0yNjEyMjcxODM2MDRaFw0zNjEyMjQxODM2MDRaMB8xHTAbBgNVBAMMFGhvbWUuY2F0dHVubmVsLmxvY2FsMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEighZDP5Ekj9kOjGdeYYho_mqh8Bsnz5sXBKfCOGxTr3ge7IaFMd3PdyR1H0wTkPlq2e6vSPXFNZcBowlW_Jxi6NWMFQwDAYDVR0TAQH_BAIwADAOBgNVHQ8BAf8EBAMCBaAwEwYDVR0lBAwwCgYIKwYBBQUHAwEwHwYDVR0RBBgwFoIUaG9tZS5jYXR0dW5uZWwubG9jYWwwCgYIKoZIzj0EAwIDRwAwRAIgDnbdqLcxtkh8lOGtZnPjbbsxiyv-22E0Eld7ofZeR68CIFEqapV9OjuCFNsGq8VT7rna_abEDedKVufHO9w8CQtZQHUBAUB2IHr1gdfDs7zNASDEzhiaAgF3BoDA46J_Ll_FR-cexMljQHcBAUB4Iw8xOTIuMC4yLjEwOjM0NzgSMTk4LjUxLjEwMC4yMDozNDc4QHkREDIwMy4wLjExMy43OjQ0MzNAegEB';

    final ini = const DeepLinkPayloadDecoder().convert(routerHomeLink);
    expect(ini, contains('[endpoint.p2p]'));
    expect(ini, contains('BEGIN CERTIFICATE'));

    final cfg = const ConfigurationDecoder().convert(ini);
    final ep = cfg.endpoint;
    expect(ep.name, 'Мой роутер');
    expect(ep.hostName, 'home.cattunnel.local');
    expect(ep.username, 'home');
    expect(ep.certificate, contains('-----BEGIN CERTIFICATE-----'));
    expect(ep.p2p, isNotNull);
    expect(ep.p2p!.isValid, isTrue);
    expect(ep.p2p!.mask, isTrue);
    expect(ep.p2p!.serviceKeys, isTrue);
    expect(ep.p2p!.rendezvous, ['192.0.2.10:3478', '198.51.100.20:3478']);
    expect(ep.p2p!.knownAddresses, ['203.0.113.7:4433']);
  });
}
