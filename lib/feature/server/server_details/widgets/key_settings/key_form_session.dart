import 'package:flutter/foundation.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';

sealed class KeyPage {
  const KeyPage();
}

class KeyHomePage extends KeyPage {
  const KeyHomePage();
}

class KeySectionsPage extends KeyPage {
  const KeySectionsPage();
}

class KeySectionPage extends KeyPage {
  final KeySection section;

  const KeySectionPage(this.section);
}

/// Where the person is on the key screen and what is half-typed.
///
/// The form widget is rebuilt from scratch on every save, so this outlives it.
class KeyFormSession extends ChangeNotifier {
  final List<KeyPage> _stack;

  /// Rows unfolded on the current page.
  final Set<String> openRows;

  /// Text of number fields that is not a number yet.
  final Map<String, String> numberDrafts = {};

  /// «Своя настройка» is picked while the scheme still equals CatWhiskers.
  bool padCustomPicked = false;

  String query = '';
  String? _scrollTo;

  KeyFormSession({KeyPage page = const KeyHomePage(), Set<String> openRows = const {}})
    : _stack = [const KeyHomePage(), if (page is! KeyHomePage) page],
      openRows = {...openRows};

  KeyPage get page => _stack.last;

  int get depth => _stack.length;

  bool get isHome => _stack.length == 1;

  void open(KeyPage page, {String? row}) {
    _stack.add(page);
    _land(row);
  }

  /// Back to the first screen, then to [page] when it is another one.
  void jump(KeyPage page, {String? row}) {
    _stack.removeRange(1, _stack.length);
    if (page is! KeyHomePage) _stack.add(page);
    _land(row);
  }

  void back() {
    if (isHome) return;
    _stack.removeLast();
    _land(null);
  }

  void _land(String? row) {
    openRows.clear();
    if (row != null) openRows.add(row);
    _scrollTo = row;
    notifyListeners();
  }

  void toggleRow(String id) {
    if (!openRows.remove(id)) openRows.add(id);
    notifyListeners();
  }

  void search(String text) {
    query = text;
    notifyListeners();
  }

  /// True once for the row the person was sent to.
  bool takeScrollTo(String id) {
    if (_scrollTo != id) return false;
    _scrollTo = null;

    return true;
  }
}
