import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/local_sources/app_split_settings_datasource_impl.dart';
import 'package:trusttunnel/feature/settings/app_split/domain/auto_bypass_apps.dart';
import 'package:trusttunnel/feature/settings/app_split/domain/ru_app_packages.dart';

void main() {
  test('suggests known Russian apps and ru.* packages only', () {
    expect(
      suggestRuApps([
        'com.idamob.tinkoff.android',
        'ru.some.newbank',
        'com.vkontakte.android',
        'org.telegram.messenger',
        'com.google.android.youtube',
      ]),
      {'com.idamob.tinkoff.android', 'ru.some.newbank', 'com.vkontakte.android'},
    );
  });

  test('PSB and other non-ru.* Russian apps from ntc.party 24031 are known without the community list', () {
    expect(
      suggestRuApps(['logo.com.mbanking', 'psb.market.app', 'com.kaspersky.kes', 'tv.okko.androidtv', 'com.foreign']),
      {'logo.com.mbanking', 'psb.market.app', 'com.kaspersky.kes', 'tv.okko.androidtv'},
    );
  });

  test('prefixes and downloaded lists', () {
    expect(
      suggestRuApps(['su.game', 'com.yandex.disk', 'com.vk.im', 'com.x.bank', 'com.foreign'], downloaded: {'com.x.bank'}),
      {'su.game', 'com.yandex.disk', 'com.vk.im', 'com.x.bank'},
    );
  });

  test('Yandex Browser stays in the VPN: prefix, known list and community lists notwithstanding', () {
    const browsers = ['com.yandex.browser', 'com.yandex.browser.beta', 'com.yandex.browser.alpha', 'com.yandex.browser.lite'];
    expect(suggestRuApps([...browsers, 'ru.yandex.searchplugin'], downloaded: browsers.toSet()), {'ru.yandex.searchplugin'});
  });

  test('AniLabX and Anixart stay in the VPN even when community lists name them', () {
    const animeApps = ['xyz.anilabx.app', 'com.swiftsoft.anixartd'];
    expect(suggestRuApps([...animeApps, 'ru.sberbankmobile']), {'ru.sberbankmobile'});
    expect(
      suggestRuApps([...animeApps, 'com.x.bank'], downloaded: {...animeApps, 'com.x.bank'}),
      {'com.x.bank'},
    );
  });

  test('saved manual user bypass for AniLabX/Anixart survives update while auto-bypass drops them', () async {
    SharedPreferences.setMockInitialValues({
      'app_split_mode': AppSplitMode.exclude.name,
      'app_split_apps_exclude': ['xyz.anilabx.app', 'com.example.local'],
      'app_split_auto_ru_cn': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final ds = AppSplitSettingsDataSourceImpl(preferences: prefs);

    final mode = await ds.getMode();
    final picked = await ds.getApps(mode);
    const installed = ['xyz.anilabx.app', 'com.swiftsoft.anixartd', 'ru.sberbankmobile', 'com.example.local'];
    final auto = AutoBypassApps(
      ru: suggestRuApps(installed, downloaded: {'xyz.anilabx.app', 'com.swiftsoft.anixartd'}),
      other: const {},
    );
    final effectiveExcluded = {...picked, ...auto.bypassing(otherOn: await ds.getAutoRuCn())};

    // User's manual exclude choice for AniLabX is preserved; Anixart (not manually picked) now uses VPN.
    expect(effectiveExcluded, contains('xyz.anilabx.app'));
    expect(effectiveExcluded, contains('com.example.local'));
    expect(effectiveExcluded, contains('ru.sberbankmobile'));
    expect(effectiveExcluded, isNot(contains('com.swiftsoft.anixartd')));
  });

  test('Uzbek apps and local tools are "other direct", not Russian', () {
    final installed = ['uz.kun.app', 'uz.uztelecom.telecom', 'com.qalpampir.qalampir.uz', 'com.nirkof.nds', 'com.whatsapp'];
    expect(suggestOtherApps(installed), {'uz.kun.app', 'uz.uztelecom.telecom', 'com.qalpampir.qalampir.uz', 'com.nirkof.nds'});
    expect(suggestRuApps(installed), isEmpty);
  });

  test('Russian apps always bypass; other automatic ones unless put back into the VPN', () {
    const auto = AutoBypassApps(ru: {'ru.sberbankmobile'}, other: {'com.tencent.mm', 'uz.kun.app'});
    expect(auto.bypassing(otherOn: true), {'ru.sberbankmobile', 'com.tencent.mm', 'uz.kun.app'});
    expect(auto.bypassing(otherOn: true, forcedVpn: ['uz.kun.app', 'ru.sberbankmobile']), {'ru.sberbankmobile', 'com.tencent.mm'});
    expect(auto.bypassing(otherOn: false), {'ru.sberbankmobile'});
  });

  test('TikTok stays in the VPN even when a Russian list names it', () {
    expect(
      suggestRuApps(['com.zhiliaoapp.musically', 'com.x.bank'], downloaded: {'com.zhiliaoapp.musically', 'com.x.bank'}),
      {'com.x.bank'},
    );
  });

  test('Chinese and vendor apps, TikTok kept in the VPN', () {
    expect(
      suggestCnApps([
        'com.vivo.appstore',
        'com.bbk.theme',
        'com.ss.android.ugc.aweme',
        'com.ss.android.ugc.trill',
        'com.zhiliaoapp.musically',
        'cn.com.omronhealthcare.omronplus.vivo',
        'com.samsung.android.app.notes',
        'com.google.android.gm',
      ]),
      {'com.vivo.appstore', 'com.bbk.theme', 'com.ss.android.ugc.aweme', 'cn.com.omronhealthcare.omronplus.vivo'},
    );
  });
}
