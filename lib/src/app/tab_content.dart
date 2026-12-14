import 'package:flutter/widgets.dart';

import 'destinations.dart';
import 'pages.dart';

class TabContent extends StatefulWidget {
  const TabContent({required this.destination, super.key});

  final AppDestination destination;

  @override
  State<TabContent> createState() => _TabContentState();
}

class _TabContentState extends State<TabContent>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;
  AppDestination? _outgoing;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1,
    )..addStatusListener(_clearOutgoing);
    _progress = _controller.drive(CurveTween(curve: Curves.easeInOutCubic));
  }

  void _clearOutgoing(AnimationStatus status) {
    if (status == AnimationStatus.completed && _outgoing != null) {
      setState(() => _outgoing = null);
    }
  }

  @override
  void didUpdateWidget(TabContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.destination != widget.destination) {
      _outgoing = oldWidget.destination;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final outgoing = reduceMotion ? null : _outgoing;
    final progress = reduceMotion ? kAlwaysCompleteAnimation : _progress;
    final travel = outgoing == null
        ? Offset.zero
        : Offset(widget.destination.index > outgoing.index ? 0.22 : -0.22, 0);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (outgoing != null)
            _layer(outgoing, Offset.zero, -travel, progress, leaving: true),
          _layer(
            widget.destination,
            travel,
            Offset.zero,
            progress,
            leaving: false,
          ),
        ],
      ),
    );
  }

  Widget _layer(
    AppDestination destination,
    Offset begin,
    Offset end,
    Animation<double> progress, {
    required bool leaving,
  }) {
    return SlideTransition(
      key: ValueKey(destination),
      position: progress.drive(Tween(begin: begin, end: end)),
      child: FadeTransition(
        opacity: leaving ? ReverseAnimation(progress) : progress,
        child: ExcludeSemantics(
          excluding: leaving,
          child: ExcludeFocus(
            excluding: leaving,
            child: IgnorePointer(
              ignoring: leaving,
              child: DestinationPage(destination),
            ),
          ),
        ),
      ),
    );
  }
}
