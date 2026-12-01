import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';

/// 清单页：该卡片的待办清单（v0.0.x 简版，M4 再做进入动效与卡片编辑）
class ListPage extends StatefulWidget {
  const ListPage({super.key, required this.listId});

  final String listId;

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    repo.addItem(widget.listId, _input.text);
    _input.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: repo,
      builder: (context, _) {
        final l = repo.listById(widget.listId);
        if (l == null) {
          // 清单已被删除：退回首页
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).maybePop();
          });
          return const Scaffold(backgroundColor: Colors.black, body: SizedBox());
        }
        final done = l.items.where((e) => e.done).length;
        return Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${l.items.isEmpty ? '' : '$done/${l.items.length} 已完成 · '}${l.items.length} 项',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.38),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: l.items.isEmpty
                      ? Center(
                          child: Text(
                            '还没有待办，添加第一条吧',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.35),
                              fontSize: 14,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          itemCount: l.items.length,
                          itemBuilder: (context, i) {
                            final item = l.items[i];
                            return Dismissible(
                              key: ValueKey(item.id),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 24),
                                color: Colors.red.withValues(alpha: 0.25),
                                child: const Icon(Icons.delete_outline,
                                    color: Colors.white70),
                              ),
                              onDismissed: (_) =>
                                  repo.removeItem(widget.listId, item.id),
                              child: CheckboxListTile(
                                value: item.done,
                                onChanged: (_) =>
                                    repo.toggleItem(widget.listId, item.id),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(
                                  item.text,
                                  style: TextStyle(
                                    color: item.done
                                        ? Colors.white
                                            .withValues(alpha: 0.35)
                                        : Colors.white
                                            .withValues(alpha: 0.92),
                                    fontSize: 15,
                                    decoration: item.done
                                        ? TextDecoration.lineThrough
                                        : TextDecoration.none,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            hintText: '添加待办…',
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.06),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 16),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _submit,
                        icon: const Icon(Icons.add_circle_outline),
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
