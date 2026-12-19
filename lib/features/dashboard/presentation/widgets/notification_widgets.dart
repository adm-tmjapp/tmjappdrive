import 'package:flutter/material.dart';

import '../../domain/document_decision.dart';

// ==========================================
// 1. CONSTANTES E TEMA
// ==========================================
class AppColors {
  static const Color background = Color(0xFF08080A);
  static const Color card = Color(0xFF141416);
  static const Color border = Color(0xFF222225);
  static const Color primaryAccent = Color(0xFFD62B78); // Rosa do App
  static const Color textPrimary = Colors.white;
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color iconBackground = Color(0xFF2A2A2D);
}

// ==========================================
// 2. MODELO DE DADOS
// ==========================================
class NotificationModel {
  final String id;
  final String title;
  final String description;
  final String time;
  final IconData icon;
  final Color iconColor;
  final bool isUnread;
  final bool isToday;

  NotificationModel({
    required this.id,
    required this.title,
    required this.description,
    required this.time,
    required this.icon,
    this.iconColor = AppColors.textPrimary,
    this.isUnread = false,
    this.isToday = false,
  });

  NotificationModel copyWith({bool? isUnread}) {
    return NotificationModel(
      id: id,
      title: title,
      description: description,
      time: time,
      icon: icon,
      iconColor: iconColor,
      isUnread: isUnread ?? this.isUnread,
      isToday: isToday,
    );
  }
}

class NotificationCenter extends ChangeNotifier {
  NotificationCenter._();

  static final NotificationCenter instance = NotificationCenter._();

  final List<NotificationModel> _notifications = [];
  final Set<String> _read = {};

  List<NotificationModel> get notifications =>
      List.unmodifiable(_notifications);
  int get unreadCount => _notifications.where((item) => item.isUnread).length;

  void replaceDocumentDecisions(List<DocumentDecision> decisions) {
    final seen = <String>{};
    final sorted =
        decisions.where((item) => seen.add(item.id)).toList()
          ..sort((a, b) => b.reviewedAt.compareTo(a.reviewedAt));
    final now = DateTime.now();
    _notifications
      ..clear()
      ..addAll(
        sorted.map((decision) {
          final date = decision.reviewedAt.toLocal();
          final today =
              date.year == now.year &&
              date.month == now.month &&
              date.day == now.day;
          final day = date.day.toString().padLeft(2, '0');
          final month = date.month.toString().padLeft(2, '0');
          final hour = date.hour.toString().padLeft(2, '0');
          final minute = date.minute.toString().padLeft(2, '0');
          return NotificationModel(
            id: decision.id,
            title: decision.title,
            description: decision.body,
            time: today ? '$hour:$minute' : '$day/$month/${date.year}',
            icon: Icons.description_outlined,
            iconColor: AppColors.primaryAccent,
            isUnread: !_read.contains(decision.id),
            isToday: today,
          );
        }),
      );
    notifyListeners();
  }

  void clear() {
    _notifications.clear();
    _read.clear();
    notifyListeners();
  }

  void markAsRead(String id) {
    final index = _notifications.indexWhere((item) => item.id == id);
    if (index == -1 || !_notifications[index].isUnread) return;
    _read.add(_notifications[index].id);
    _notifications[index] = _notifications[index].copyWith(isUnread: false);
    notifyListeners();
  }

  void markAllAsRead() {
    if (unreadCount == 0) return;
    for (var index = 0; index < _notifications.length; index++) {
      _read.add(_notifications[index].id);
      _notifications[index] = _notifications[index].copyWith(isUnread: false);
    }
    notifyListeners();
  }
}

// ==========================================
// 3. TELA PRINCIPAL
// ==========================================
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.refresh,
    required this.openDocumentDecision,
  });

  final Future<void> Function() refresh;
  final Future<void> Function(String id) openDocumentDecision;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _loading = true;
  bool _loadFailed = false;

  NotificationCenter get _center => NotificationCenter.instance;

  @override
  void initState() {
    super.initState();
    _center.addListener(_onNotificationsChanged);
    _refresh();
  }

  @override
  void dispose() {
    _center.removeListener(_onNotificationsChanged);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      await widget.refresh();
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onNotificationsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Notificações',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: _center.unreadCount == 0 ? null : _center.markAllAsRead,
            child: const Text(
              'Marcar como lidas',
              style: TextStyle(
                color: AppColors.primaryAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_loadFailed)
            TextButton(
              onPressed: _refresh,
              child: const Text('Não foi possível atualizar. Tentar novamente'),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                children: [
                  if (_center.notifications.isEmpty &&
                      !_loading &&
                      !_loadFailed)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Você ainda não tem notificações.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  if (_center.notifications.any((item) => item.isToday))
                    _buildSectionTitle('Hoje'),
                  ..._center.notifications
                      .where((notification) => notification.isToday)
                      .map(
                        (notif) => NotificationCard(
                          notification: notif,
                          onTap: () => widget.openDocumentDecision(notif.id),
                        ),
                      ),
                  const SizedBox(height: 16),
                  if (_center.notifications.any((item) => !item.isToday))
                    _buildSectionTitle('Anteriores'),
                  ..._center.notifications
                      .where((notification) => !notification.isToday)
                      .map(
                        (notif) => NotificationCard(
                          notification: notif,
                          onTap: () => widget.openDocumentDecision(notif.id),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

// ==========================================
// COMPONENTE: CARD DE NOTIFICAÇÃO
// ==========================================
class NotificationCard extends StatelessWidget {
  final NotificationModel notification;
  final VoidCallback? onTap;

  const NotificationCard({super.key, required this.notification, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Indicador de "Não lido" (Bolinha rosa)
              SizedBox(
                width: 12,
                child:
                    notification.isUnread
                        ? Container(
                          margin: const EdgeInsets.only(top: 18),
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: AppColors.primaryAccent,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primaryAccent.withValues(
                                  alpha: 0.6,
                                ),
                                blurRadius: 6,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        )
                        : const SizedBox(),
              ),
              // Ícone circular
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: AppColors.iconBackground,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  notification.icon,
                  color: notification.iconColor,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              // Textos
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          notification.title,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          notification.time,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      notification.description,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        height: 1.4, // Melhora a legibilidade (line-height)
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
