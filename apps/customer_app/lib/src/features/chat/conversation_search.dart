import 'package:design_system/design_system.dart';

import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:flutter/material.dart';

class ConversationSearch extends StatefulWidget {
  const ConversationSearch({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<ConversationSearch> createState() => _ConversationSearchState();
}

class _ConversationSearchState extends State<ConversationSearch> {
  Timer? _debounce;
  int _revision = 0;
  bool _loading = false;
  bool _searched = false;
  bool _failed = false;
  List<Map<String, dynamic>> _results = [];

  void _change(String text) {
    _debounce?.cancel();
    final revision = ++_revision;
    final query = text.trim();
    setState(() {
      _loading = query.isNotEmpty;
      _searched = false;
      _failed = false;
      _results = [];
    });
    if (query.isEmpty) return;
    _debounce = Timer(Duration(milliseconds: 350), () async {
      try {
        final results = await widget.api.conversations(query: query);
        if (!mounted || revision != _revision) return;
        setState(() {
          _results = results;
          _searched = true;
          _loading = false;
        });
      } catch (_) {
        if (!mounted || revision != _revision) return;
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.searchConversations),
      content: SizedBox(
        width: 440,
        height:
            (MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom -
                    220)
                .clamp(120.0, 360.0),
        child: Column(
          children: [
            TextField(
              autofocus: true,
              maxLength: 120,
              onChanged: _change,
              decoration: InputDecoration(
                labelText: context.l10n.searchHint,
                prefixIcon: Icon(Icons.search),
              ),
            ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator())
                  : _failed
                  ? Center(child: Text(context.l10n.searchError))
                  : !_searched
                  ? Center(child: Text(context.l10n.searchStart))
                  : _results.isEmpty
                  ? Center(child: Text(context.l10n.searchEmpty))
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) => ListTile(
                        leading: Icon(Icons.chat_bubble_outline),
                        title: Text(_results[index]['title'] as String),
                        onTap: () => Navigator.pop(
                          context,
                          _results[index]['id'] as int,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.close),
        ),
      ],
    );
  }
}
