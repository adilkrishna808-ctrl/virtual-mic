import 'package:flutter/material.dart';

class PowerSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const PowerSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  State<PowerSwitch> createState() => _PowerSwitchState();
}

class _PowerSwitchState extends State<PowerSwitch> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _pulseAnimation = Tween<double>(begin: 4.0, end: 16.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    if (widget.value) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant PowerSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      if (widget.value) {
        _pulseController.repeat(reverse: true);
      } else {
        _pulseController.stop();
      }
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const activeColor = Color(0xFF10B981);
    final inactiveColor = Colors.grey.shade800;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.value ? 'TRANSMITTING' : 'STANDBY',
          style: TextStyle(
            color: widget.value ? activeColor : Colors.grey.shade500,
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.0,
            shadows: widget.value
                ? [
                    Shadow(
                      color: activeColor.withOpacity(0.5),
                      blurRadius: 8.0,
                    ),
                  ]
                : null,
          ),
        ),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: () => widget.onChanged(!widget.value),
          child: AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, child) {
              return Container(
                width: 120,
                height: 50,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(25),
                  color: const Color(0xFF0F0F26),
                  border: Border.all(
                    color: widget.value ? activeColor.withOpacity(0.6) : Colors.grey.shade700,
                    width: 2,
                  ),
                  boxShadow: widget.value
                      ? [
                          BoxShadow(
                            color: activeColor.withOpacity(0.4),
                            blurRadius: _pulseAnimation.value,
                            spreadRadius: _pulseAnimation.value / 4,
                          ),
                        ]
                      : null,
                ),
                child: Stack(
                  children: [
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutBack,
                      alignment: widget.value ? Alignment.centerRight : Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: widget.value
                                  ? [
                                      Colors.white,
                                      const Color(0xFF34D399),
                                      const Color(0xFF047857),
                                    ]
                                  : [
                                      Colors.grey.shade300,
                                      Colors.grey.shade600,
                                      Colors.grey.shade800,
                                    ],
                              stops: const [0.0, 0.4, 1.0],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.6),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                              if (widget.value)
                                BoxShadow(
                                  color: activeColor.withOpacity(0.8),
                                  blurRadius: 10,
                                  spreadRadius: 2,
                                ),
                            ],
                          ),
                          child: Center(
                            child: Icon(
                              Icons.power_settings_new_rounded,
                              size: 20,
                              color: widget.value ? Colors.white : Colors.grey.shade400,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
