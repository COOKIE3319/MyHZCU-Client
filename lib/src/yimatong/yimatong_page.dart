import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/service_catalog.dart';
import 'yimatong_controller.dart';
import 'yimatong_models.dart';

/// Pixel-faithful replication of HZCU 一码通 (`https://iapp.hzcu.edu.cn/qr-code/#/`).
class YimatongPage extends ConsumerStatefulWidget {
  const YimatongPage({super.key});

  @override
  ConsumerState<YimatongPage> createState() => _YimatongPageState();
}

class _YimatongPageState extends ConsumerState<YimatongPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _spinController;
  bool _zoomed = false;
  String? _shownWarning;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(yimatongProvider.notifier).load();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(yimatongProvider.notifier).load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _spinController.dispose();
    super.dispose();
  }

  void _syncSpinner(bool spinning) {
    if (spinning) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else if (_spinController.isAnimating) {
      _spinController.stop();
      _spinController.reset();
    }
  }

  Future<void> _showAlert(String message) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('温馨提示'),
          content: Text(message),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF005598),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('确认'),
            ),
          ],
        );
      },
    );
  }

  void _openCardInfo() {
    context.pushNamed(yimatongInfoRoute);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(yimatongProvider);
    _syncSpinner(state.isRefreshing);

    ref.listen<YimatongState>(yimatongProvider, (previous, next) {
      final warning = next.expiryWarning;
      if (warning != null && warning != _shownWarning) {
        _shownWarning = warning;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _showAlert(warning);
          }
        });
      }
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(content: Text(err), duration: const Duration(seconds: 2)),
        );
      }
    });

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: const Color(0xFFF5F7FA),
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              elevation: 0,
              scrolledUnderElevation: 0,
              centerTitle: true,
              systemOverlayStyle: SystemUiOverlayStyle.light,
              leading: IconButton(
                tooltip: '返回',
                icon: const Icon(Icons.arrow_back_ios_new, size: 20),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: const Text(
                '一码通',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              actions: [
                IconButton(
                  tooltip: '卡片信息',
                  icon: const Icon(Icons.more_horiz, color: Colors.white),
                  onPressed: _openCardInfo,
                ),
              ],
            ),
            body: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth > 500;
                final pageWidth = math.min(constraints.maxWidth, 430.0);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      'assets/images/yimatong_page_bg.png',
                      fit: isWide ? BoxFit.cover : BoxFit.fill,
                      alignment: Alignment.bottomCenter,
                    ),
                    SingleChildScrollView(
                      child: Center(
                        child: SizedBox(
                          width: pageWidth,
                          child: _YimatongBody(
                            width: pageWidth,
                            state: state,
                            spinController: _spinController,
                            onTapQr: () {
                              if (state.qrText.isNotEmpty) {
                                setState(() => _zoomed = true);
                              }
                            },
                            onTapRefresh: () {
                              if (state.overdue) {
                                _showAlert(
                                  state.expiryWarning ?? '您的校园卡已过有效期，请持有效证明至校园卡服务中心处理。咨询电话：88018495。',
                                );
                                return;
                              }
                              ref
                                  .read(yimatongProvider.notifier)
                                  .refreshQrCode();
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (_zoomed && state.qrText.isNotEmpty)
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _zoomed = false),
                child: ColoredBox(
                  color: Colors.white,
                  child: Center(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size =
                            math.min(
                              constraints.maxWidth,
                              constraints.maxHeight,
                            ) *
                            0.8;
                        return _EmbeddedLogoQr(data: state.qrText, size: size);
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _YimatongBody extends StatelessWidget {
  const _YimatongBody({
    required this.width,
    required this.state,
    required this.spinController,
    required this.onTapQr,
    required this.onTapRefresh,
  });

  final double width;
  final YimatongState state;
  final AnimationController spinController;
  final VoidCallback onTapQr;
  final VoidCallback onTapRefresh;

  @override
  Widget build(BuildContext context) {
    final YimatongUserInfo? info = state.userInfo;
    final hPad = width * 0.074667;
    final cardWidth = width * 0.749333;
    final cardHeight = width * 0.805333;
    final qrSize = width * 0.581333;

    const inkColor = Color(0xFF333333);
    const accentBlue = Color(0xFF005598);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: width * 0.101333),
          Text(
            '姓名：${info?.accName ?? ''}',
            style: TextStyle(
              color: inkColor,
              fontSize: width * 0.053333,
              fontWeight: FontWeight.w500,
              height: 1.4,
            ),
          ),
          SizedBox(height: width * 0.037333),
          Text(
            '学号/工号：${info?.perCode ?? ''}',
            style: TextStyle(
              color: inkColor,
              fontSize: width * 0.037333,
              fontWeight: FontWeight.w400,
              height: 1.4,
            ),
          ),
          SizedBox(height: width * 0.026667),
          Text(
            '学院/所在单位：${info?.accDepName ?? ''}',
            style: TextStyle(
              color: inkColor,
              fontSize: width * 0.037333,
              fontWeight: FontWeight.w400,
              height: 1.4,
            ),
          ),
          SizedBox(height: width * 0.106667),
          Center(
            child: Container(
              width: cardWidth,
              height: cardHeight,
              decoration: const BoxDecoration(
                image: DecorationImage(
                  image: AssetImage('assets/images/yimatong_code_bg.png'),
                  fit: BoxFit.fill,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(height: width * 0.061333),
                  SizedBox.square(
                    dimension: qrSize,
                    child: state.qrText.isNotEmpty
                        ? GestureDetector(
                            onTap: onTapQr,
                            child: _EmbeddedLogoQr(
                              data: state.qrText,
                              size: qrSize,
                            ),
                          )
                        : Center(
                            child: state.overdue || state.errorMessage != null
                                ? Text(
                                    '加载失败',
                                    style: TextStyle(
                                      color: inkColor,
                                      fontSize: width * 0.037333,
                                    ),
                                  )
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SizedBox.square(
                                        dimension: 28,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: accentBlue,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        '加载中...',
                                        style: TextStyle(
                                          color: const Color(0xFF969799),
                                          fontSize: width * 0.034,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                  ),
                  SizedBox(height: width * 0.026667),
                  Text(
                    '此码可用于消费支付、校门通行、图书借阅等',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: inkColor,
                      fontSize: width * 0.032,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  SizedBox(height: width * 0.026667),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTapRefresh,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            '（',
                            style: TextStyle(
                              color: accentBlue,
                              fontSize: width * 0.032,
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: width * 0.013333,
                            ),
                            child: RotationTransition(
                              turns: spinController,
                              child: Image.asset(
                                'assets/images/yimatong_refresh.png',
                                width: width * 0.032,
                                height: width * 0.032,
                              ),
                            ),
                          ),
                          Text(
                            '${state.isRefreshing ? '刷新中' : '刷新二维码'}）',
                            style: TextStyle(
                              color: accentBlue,
                              fontSize: width * 0.032,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: width * 0.12),
        ],
      ),
    );
  }
}

class _EmbeddedLogoQr extends StatelessWidget {
  const _EmbeddedLogoQr({required this.data, required this.size});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final logoSize = size * 0.2;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          QrImageView(
            data: data,
            version: QrVersions.auto,
            errorCorrectionLevel: QrErrorCorrectLevel.M,
            size: size,
            padding: EdgeInsets.zero,
            gapless: true,
            backgroundColor: Colors.transparent,
            eyeStyle: const QrEyeStyle(
              eyeShape: QrEyeShape.square,
              color: Colors.black,
            ),
            dataModuleStyle: const QrDataModuleStyle(
              dataModuleShape: QrDataModuleShape.square,
              color: Colors.black,
            ),
          ),
          IgnorePointer(
            child: Container(
              width: logoSize,
              height: logoSize,
              padding: EdgeInsets.all(math.max(1.0, size * 0.005)),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(
                  math.max(2.0, size * 0.008),
                ),
              ),
              child: Image.asset(
                'assets/images/yimatong_logo.png',
                fit: BoxFit.contain,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
