import 'package:flutter/material.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 展示本次读取的来源差异；取消不改变设计，应用不等于生成或运行验收。
Future<bool> confirmServiceSourceReview(
  BuildContext context,
  RepositorySourceReview review,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('审查当前职责的实现来源'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已读取所选源码并校验当前设计。装配需要 ${review.modules.length} 个框架模块；'
                  '增加 ${review.addedContracts.length} 项实现绑定，'
                  '移除 ${review.removedContracts.length} 项旧绑定，'
                  '变更 ${review.changedBindings.length} 项既有绑定。',
                ),
                const SizedBox(height: 12),
                Text(
                  review.previousDigest == review.nextDigest
                      ? '源码摘要与原记录一致。'
                      : '源码摘要与原记录不同：能力变化或源码修改都会改变本次装配闭包。请核对下面的明细。',
                ),
                const SizedBox(height: 12),
                const Text(
                  '应用仅更新当前设计的来源与实现绑定，保留服务、配置和需求。'
                  '不会写入工程；正式生成仍核对源码、受管文件与用户文件，运行需另行验收。',
                ),
                ExpansionTile(
                  title: const Text('来源摘要与绑定明细'),
                  children: [
                    SelectableText(
                      '原摘要：${review.previousDigest ?? '未绑定'}\n新摘要：${review.nextDigest}\n'
                      '模块：\n${review.modules.join('\n')}\n'
                      '增加：\n${review.addedContracts.join('\n')}\n'
                      '移除：\n${review.removedContracts.join('\n')}\n'
                      '变更：\n${review.changedBindings.map((change) => '${change['contractRef']}\n原：${change['before']}\n现：${change['after']}').join('\n')}',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消，保留原绑定'),
          ),
          FilledButton(
            key: const ValueKey('apply-service-source-review'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('应用已审查的来源'),
          ),
        ],
      ),
    ) ??
    false;
