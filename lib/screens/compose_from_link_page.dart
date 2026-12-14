import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/screens/compose_post_page.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/utils/compose_link.dart';

/// Where a compose link lands (`/compose?…`): reads the user's channels,
/// then becomes the new-post screen filled in from the link, on the channel
/// last posted to (the Feeds button's rule).
class ComposeFromLinkPage extends StatefulWidget {
  final ComposePrefill prefill;

  const ComposeFromLinkPage({super.key, required this.prefill});

  @override
  State<ComposeFromLinkPage> createState() => _ComposeFromLinkPageState();
}

class _ComposeFromLinkPageState extends State<ComposeFromLinkPage> {
  List<Channel>? _channels;
  Channel? _initial;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var channels = <Channel>[];
    try {
      final resp = await PublicOSChannels.getChannelsFromAllServers();
      if (resp.success && resp.data != null) channels = resp.data!.channels;
    } catch (e) {
      debugPrint('[compose] channels failed: $e');
    }
    final initial = channels.isEmpty
        ? null
        : await ComposePostPage.lastPostedChannel(channels);
    if (!mounted) return;
    setState(() {
      _channels = channels;
      _initial = initial;
    });
  }

  @override
  Widget build(BuildContext context) {
    final channels = _channels;
    if (channels != null && channels.isNotEmpty) {
      return ComposePostPage(
        channels: channels,
        initialChannel: _initial,
        prefill: widget.prefill,
      );
    }
    final tokens = GlassTokens.of(context);
    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: tokens.starkWhite),
      ),
      body: Center(
        child: channels == null
            ? const PhigitalLoadingWidget(size: 28, showShadows: false)
            : Text(
                context.l10n.composeLinkNoChannel,
                style: TextStyle(color: tokens.textDim, fontSize: 14),
              ),
      ),
    );
  }
}
