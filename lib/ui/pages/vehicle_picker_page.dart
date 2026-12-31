import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/privacy.dart';
import '../../core/theme.dart';
import '../../models/vehicle.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart';

/// 打开车辆选择底部弹层。多车时用于切换，单车时也可查看车辆档案。
/// 点击车辆卡调用 `controller.selectVehicle(vin)`，完成后自动收起。
Future<void> showVehiclePicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.58),
    builder: (BuildContext sheetContext) => const _VehiclePickerSheet(),
  );
}

class _VehiclePickerSheet extends StatefulWidget {
  const _VehiclePickerSheet();

  @override
  State<_VehiclePickerSheet> createState() => _VehiclePickerSheetState();
}

class _VehiclePickerSheetState extends State<_VehiclePickerSheet> {
  String? _selectingVin;

  Future<void> _select(Vehicle vehicle) async {
    if (_selectingVin != null) return;
    final controller = context.read<AppController>();
    if (vehicle.vin == controller.selectedVin) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _selectingVin = vehicle.vin);
    try {
      await controller.selectVehicle(vehicle.vin);
    } catch (_) {
      // 失败信息由 Shell 统一提示；这里只负责收起加载态。
    }
    if (!mounted) return;
    setState(() => _selectingVin = null);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final colors = AppColors.of(context);
    final vehicles = controller.vehicles;
    final privacy = controller.settings.privacyMode;
    final maxListHeight = MediaQuery.sizeOf(context).height * 0.52;
    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: colors.cardBorder),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 32,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textFaint.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                '选择车辆',
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                  color: colors.textPrimary,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '共 ${vehicles.length} 辆 · 只读车辆列表，切换后将读取对应车况与能耗',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlassIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (vehicles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: EmptyState(
                    icon: Icons.directions_car_outlined,
                    title: '暂无可选车辆',
                    message:
                        '同步车辆列表后，可在这里切换本人或授权车辆。',
                    compact: true,
                  ),
                )
              else
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxListHeight),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const ClampingScrollPhysics(),
                    itemCount: vehicles.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (BuildContext context, int index) {
                      final v = vehicles[index];
                      return _VehicleOptionCard(
                        vehicle: v,
                        selected: v.vin == controller.selectedVin,
                        privacy: privacy,
                        selecting: _selectingVin == v.vin,
                        disabled: _selectingVin != null,
                        onTap: () => _select(v),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 13,
                      color: colors.textFaint,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '仅列出当前账号本人或已授权车辆；隐私模式开启时车牌与 VIN 会脱敏显示。',
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textFaint,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VehicleOptionCard extends StatelessWidget {
  const _VehicleOptionCard({
    required this.vehicle,
    required this.selected,
    required this.privacy,
    required this.selecting,
    required this.disabled,
    required this.onTap,
  });

  final Vehicle vehicle;
  final bool selected;
  final bool privacy;
  final bool selecting;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final plate = vehicle.plateNumber?.trim();
    final plateText = (plate == null || plate.isEmpty)
        ? '车牌未提供'
        : maskPlate(plate, privacy: privacy);
    final vin = vehicle.vin.trim();
    final vinText =
        vin.isEmpty ? 'VIN 未提供' : 'VIN ${maskVin(vin, privacy: privacy)}';
    final radius = BorderRadius.circular(20);
    final borderColor =
        selected ? colors.teal.withValues(alpha: 0.52) : colors.cardBorder;
    final bg = selected
        ? colors.teal.withValues(alpha: 0.09)
        : colors.cardHi.withValues(alpha: 0.72);
    final Widget content = Padding(
      padding: const EdgeInsets.fromLTRB(13, 13, 12, 13),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: (selected ? colors.teal : colors.textMuted)
                  .withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (selected ? colors.teal : colors.cardBorder)
                    .withValues(alpha: selected ? 0.35 : 0.9),
              ),
            ),
            child: Icon(
              Icons.directions_car_filled_rounded,
              size: 22,
              color: selected ? colors.teal : colors.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        vehicle.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                          letterSpacing: -0.1,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 8,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      plateText,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: privacy ? colors.teal : colors.textMuted,
                        height: 1.3,
                      ),
                    ),
                    Text(
                      vinText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textFaint,
                        height: 1.3,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: <Widget>[
                    StatusChip(
                      label: vehicle.relationLabel,
                      tone: vehicle.relation == '2'
                          ? ChipTone.orange
                          : ChipTone.teal,
                      icon: vehicle.relation == '2'
                          ? Icons.handshake_outlined
                          : Icons.verified_user_outlined,
                      dense: true,
                    ),
                    if (selected)
                      const StatusChip(
                        label: '当前查看',
                        tone: ChipTone.teal,
                        icon: Icons.check_rounded,
                        dense: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (selecting)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.teal,
              ),
            )
          else
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 22,
              color: selected ? colors.teal : colors.textFaint,
            ),
        ],
      ),
    );
    return Opacity(
      opacity: disabled && !selecting ? 0.55 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('vehicle-option-${vehicle.vin}'),
          onTap: disabled ? null : onTap,
          child: content,
        ),
      ),
    );
  }
}
