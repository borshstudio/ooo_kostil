import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/warehouse_prototype.dart';

void main() {
  testWidgets('Wheel and trackpad keep the target and scroll direction', (
    tester,
  ) async {
    final scrolls = <(Offset, double)>[];
    await tester.pumpWidget(
      Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 30, top: 40),
          child: PrototypeScrollInput(
            onScroll: (position, delta) => scrolls.add((position, delta)),
            child: const SizedBox(width: 300, height: 200),
          ),
        ),
      ),
    );

    const position = Offset(90, 120);
    const localPosition = Offset(60, 80);
    await tester.sendEventToBinding(
      const PointerScrollEvent(position: position, scrollDelta: Offset(0, 40)),
    );

    final trackpad = TestPointer(2, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(trackpad.panZoomStart(position));
    await tester.sendEventToBinding(
      trackpad.panZoomUpdate(position, pan: const Offset(0, -0.5)),
    );
    await tester.sendEventToBinding(
      trackpad.panZoomUpdate(position, pan: const Offset(0, -13.5)),
    );
    await tester.sendEventToBinding(
      trackpad.panZoomUpdate(position, pan: const Offset(0, -9.5)),
    );
    await tester.sendEventToBinding(
      trackpad.panZoomUpdate(position, pan: const Offset(15, -9.5)),
    );
    await tester.sendEventToBinding(trackpad.panZoomEnd());

    expect(scrolls, [
      (localPosition, 40.0),
      (localPosition, 0.5),
      (localPosition, 13.0),
      (localPosition, -4.0),
    ]);
  });
}
