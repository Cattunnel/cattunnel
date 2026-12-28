import 'package:trusttunnel/common/error/model/presentation_exception.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/model/server.dart';

abstract class ServersScopeController {
  abstract final List<Server> servers;
  abstract final List<Chain> chains;
  abstract final Server? selectedServer;
  abstract final Chain? selectedChain;
  abstract final ActiveTarget? activeTarget;
  abstract final PresentationException? error;
  abstract final bool loading;

  ChainTarget resolveChain(Chain chain);

  abstract final void Function() fetchServers;
  abstract final void Function(String? serverId) pickServer;
  abstract final void Function(String? chainId) pickChain;
  abstract final void Function(String serverId) toggleFavorite;
}
