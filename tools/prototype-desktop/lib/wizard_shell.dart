import 'package:flutter/material.dart';

/// Responsive navigation frame. The content owns its scrolling and footer.
class WizardShell extends StatelessWidget {
  final List<dynamic> questions;
  final int currentStep;
  final bool showingPlan;
  final ValueChanged<int>? onStep;
  final Widget child;

  const WizardShell(
      {super.key,
      required this.questions,
      required this.currentStep,
      required this.showingPlan,
      required this.onStep,
      required this.child});

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, bounds) {
        final wide = bounds.maxWidth >= 1000;
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (wide)
            SizedBox(
              width: 240,
              child: Material(
                color: const Color(0xffedf2ed),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                          padding: EdgeInsets.fromLTRB(24, 28, 24, 8),
                          child: Text('BUILD YOUR SERVER',
                              style:
                                  TextStyle(fontSize: 11, letterSpacing: 1.6))),
                      const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 24),
                          child: Text('从需求到运行时',
                              style: TextStyle(
                                  fontSize: 23, fontWeight: FontWeight.w700))),
                      const SizedBox(height: 18),
                      Expanded(
                          child: ListView.builder(
                        itemCount: questions.length,
                        itemBuilder: (context, index) => ListTile(
                          dense: true,
                          selected: !showingPlan && currentStep == index,
                          selectedTileColor: const Color(0xffdce8de),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 24),
                          leading: Text((index + 1).toString().padLeft(2, '0'),
                              style: const TextStyle(
                                  fontFamily: 'monospace', fontSize: 12)),
                          title: Text(questions[index]['label'] as String),
                          trailing: !showingPlan && currentStep == index
                              ? const Icon(Icons.arrow_right, size: 16)
                              : null,
                          onTap: onStep == null ? null : () => onStep!(index),
                        ),
                      )),
                      const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('按需选择 · 显式配置\n先审查计划，再生成工程',
                              style: TextStyle(
                                  color: Color(0xff637367),
                                  height: 1.7,
                                  fontSize: 12))),
                    ]),
              ),
            ),
          Expanded(
              child: Column(children: [
            LinearProgressIndicator(
                minHeight: 3,
                value: questions.isEmpty
                    ? 0
                    : showingPlan
                        ? 1
                        : (currentStep + 1) / questions.length),
            Expanded(
                child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: Padding(
                          padding: EdgeInsets.all(wide ? 36 : 16),
                          child: child),
                    ))),
          ])),
        ]);
      });
}
