import '../config/app_config.dart';

class CategoryModel {
  final String id;
  final String? businessId;
  final String nama;
  final DateTime? createdAt;

  CategoryModel({
    required this.id,
    this.businessId,
    required this.nama,
    this.createdAt,
  });

  factory CategoryModel.fromMap(Map<String, dynamic> map) {
    return CategoryModel(
      id: map['id']?.toString() ?? '',
      businessId: map['business_id']?.toString(),
      nama: map['nama']?.toString() ?? '',
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString())
          : null,
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class ProductModel {
  final String id;
  final String? businessId;
  final String? kategoriId;
  final String? kategoriNama;
  final String nama;
  final double hargaJual;
  final double hargaBeli;
  final int stok;
  final String? satuan;
  final String? gambarUrl;
  final DateTime? createdAt;

  ProductModel({
    required this.id,
    this.businessId,
    this.kategoriId,
    this.kategoriNama,
    required this.nama,
    required this.hargaJual,
    this.hargaBeli = 0.0,
    required this.stok,
    this.satuan,
    this.gambarUrl,
    this.createdAt,
  });

  double get keuntunganPerUnit => hargaJual - hargaBeli;
  double get marginPersen =>
      hargaJual <= 0 ? 0 : (keuntunganPerUnit / hargaJual) * 100;

  factory ProductModel.fromMap(Map<String, dynamic> map) {
    return ProductModel(
      id: map['id']?.toString() ?? '',
      businessId: map['business_id']?.toString(),
      kategoriId: map['kategori_id']?.toString(),
      kategoriNama:
          map['kategori_nama']?.toString() ??
          (map['categories'] is Map
              ? map['categories']['nama']?.toString()
              : null),
      nama: map['nama']?.toString() ?? '',
      hargaJual: (map['harga_jual'] as num?)?.toDouble() ?? 0.0,
      hargaBeli: (map['harga_beli'] as num?)?.toDouble() ?? 0.0,
      stok: (map['stok'] as num?)?.toInt() ?? 0,
      satuan: map['satuan']?.toString(),
      gambarUrl: map['gambar_url']?.toString(),
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString())
          : (map['tanggal'] != null
                ? DateTime.tryParse(map['tanggal'].toString())
                : null),
    );
  }

  Map<String, dynamic> toInsertMap() {
    final map = <String, dynamic>{
      'nama': nama.trim(),
      'harga_jual': hargaJual,
      'harga_beli': hargaBeli,
      'stok': stok,
    };
    if (businessId != null && businessId!.isNotEmpty) {
      map['business_id'] = businessId;
    }
    if (kategoriId != null && kategoriId!.isNotEmpty) {
      map['kategori_id'] = kategoriId;
    }
    if (satuan != null && satuan!.trim().isNotEmpty) {
      map['satuan'] = satuan!.trim();
    }
    if (gambarUrl != null && gambarUrl!.trim().isNotEmpty) {
      map['gambar_url'] = gambarUrl!.trim();
    }
    return map;
  }

  ProductModel copyWith({
    String? id,
    String? businessId,
    String? kategoriId,
    String? kategoriNama,
    String? nama,
    double? hargaJual,
    double? hargaBeli,
    int? stok,
    String? satuan,
    String? gambarUrl,
    DateTime? createdAt,
  }) {
    return ProductModel(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      kategoriId: kategoriId ?? this.kategoriId,
      kategoriNama: kategoriNama ?? this.kategoriNama,
      nama: nama ?? this.nama,
      hargaJual: hargaJual ?? this.hargaJual,
      hargaBeli: hargaBeli ?? this.hargaBeli,
      stok: stok ?? this.stok,
      satuan: satuan ?? this.satuan,
      gambarUrl: gambarUrl ?? this.gambarUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class ExpenseModel {
  final String id;
  final String? businessId;
  final String? userId;
  final String namaPengeluaran;
  final String? kategori;
  final double jumlah;
  final String? keterangan;
  final DateTime tanggal;
  final DateTime? createdAt;

  ExpenseModel({
    required this.id,
    this.businessId,
    this.userId,
    required this.namaPengeluaran,
    this.kategori,
    required this.jumlah,
    this.keterangan,
    required this.tanggal,
    this.createdAt,
  });

  factory ExpenseModel.fromMap(Map<String, dynamic> map) {
    return ExpenseModel(
      id: map['id']?.toString() ?? '',
      businessId: map['business_id']?.toString(),
      userId: map['user_id']?.toString(),
      namaPengeluaran: map['nama_pengeluaran']?.toString() ?? '',
      kategori: map['kategori']?.toString(),
      jumlah: (map['jumlah'] as num?)?.toDouble() ?? 0.0,
      keterangan: map['keterangan']?.toString(),
      tanggal:
          DateTime.tryParse(map['tanggal']?.toString() ?? '') ?? DateTime.now(),
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toInsertMap() {
    return {
      if (businessId != null) 'business_id': businessId,
      if (userId != null) 'user_id': userId,
      'nama_pengeluaran': namaPengeluaran,
      'kategori': kategori,
      'jumlah': jumlah,
      'keterangan': keterangan,
      'tanggal': tanggal.toIso8601String(),
    };
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class TransactionItem {
  final String? id;
  final String? transactionId;
  final String? productId;
  final String namaProduk;
  final double harga;
  final double hargaModal;
  final double keuntungan;
  final int jumlah;
  final double subtotal;

  TransactionItem({
    this.id,
    this.transactionId,
    this.productId,
    required this.namaProduk,
    required this.harga,
    this.hargaModal = 0,
    this.keuntungan = 0,
    required this.jumlah,
    required this.subtotal,
  });

  factory TransactionItem.fromMap(Map<String, dynamic> map) {
    final harga = (map['harga'] as num?)?.toDouble() ?? 0.0;
    final jumlah = (map['jumlah'] as num?)?.toInt() ?? 0;
    final subtotal = (map['subtotal'] as num?)?.toDouble() ?? (harga * jumlah);
    final hargaModalUnit = (map['harga_modal'] as num?)?.toDouble() ?? 0.0;
    final keuntungan =
        (map['keuntungan'] as num?)?.toDouble() ??
        (subtotal - (hargaModalUnit * jumlah));
    return TransactionItem(
      id: map['id']?.toString(),
      transactionId: map['transaction_id']?.toString(),
      productId: map['product_id']?.toString(),
      namaProduk: map['nama_produk']?.toString() ?? '',
      harga: harga,
      hargaModal: hargaModalUnit,
      keuntungan: keuntungan,
      jumlah: jumlah,
      subtotal: subtotal,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'transaction_id': transactionId,
    'product_id': productId,
    'nama_produk': namaProduk,
    'harga': harga,
    'harga_modal': hargaModal,
    'keuntungan': keuntungan,
    'jumlah': jumlah,
    'subtotal': subtotal,
  };

  Map<String, dynamic> toRpcItem() => {
    'product_id': productId,
    'jumlah': jumlah,
  };
}

class TransactionModel {
  final String id;
  final String? userId;
  final String? businessId;
  final String? nomorTransaksi;
  final String? clientTxId;
  final double total;
  final double dibayar;
  final double kembalian;
  final String metodePembayaran;
  final String status; // 'berhasil', 'pending_sync', 'sync_failed'
  final String? syncError;
  final DateTime createdAt; // Disimpan dalam UTC
  final List<TransactionItem> items;
  final String? cashierName;

  TransactionModel({
    required this.id,
    this.userId,
    this.businessId,
    this.nomorTransaksi,
    this.clientTxId,
    required this.total,
    required this.dibayar,
    required this.kembalian,
    required this.metodePembayaran,
    this.status = 'berhasil',
    this.syncError,
    required DateTime createdAt,
    this.items = const [],
    this.cashierName,
  }) : createdAt = createdAt.toUtc();

  double get totalModal =>
      items.fold(0.0, (s, i) => s + (i.hargaModal * i.jumlah));
  double get totalKeuntungan => items.fold(0.0, (s, i) => s + i.keuntungan);

  bool get isOfflinePending =>
      status == 'pending_sync' || status == 'sync_failed';
  bool get isSyncFailed => status == 'sync_failed';
  bool get isSuccessful => status == 'berhasil';

  /// Label indikator status sinkronisasi transaksi untuk UI.
  String get syncStatusLabel {
    switch (status) {
      case 'pending_sync':
        return 'Menunggu Sinkronisasi';
      case 'sync_failed':
        return 'Gagal Sinkronisasi';
      case 'berhasil':
        return 'Berhasil Disinkronkan';
      default:
        return status;
    }
  }

  /// Nomor transaksi persisten dari server (`TRX-0001`),
  /// atau identitas sementara (`OFFLINE-...`) saat belum disinkronkan.
  String get formattedInvoiceNo {
    final serverNo = nomorTransaksi?.trim();
    if (serverNo != null && serverNo.isNotEmpty) {
      return serverNo;
    }
    final localNo = clientTxId?.trim();
    if (localNo != null && localNo.isNotEmpty) {
      return localNo;
    }
    if (id.startsWith('OFFLINE-') || id.startsWith('offline_')) {
      return id;
    }
    final compact = id.replaceAll('-', '').toUpperCase();
    final shortCode = compact.length >= 4 ? compact.substring(0, 4) : compact;
    return shortCode.isNotEmpty ? 'TRX-$shortCode' : 'TRX-0000';
  }

  DateTime get createdAtWib => WibTime.toWib(createdAt);
  String get formattedDateWib => WibTime.formatDate(createdAt);
  String get formattedTimeWib => WibTime.formatTime(createdAt);
  String get formattedDateTimeWib => WibTime.formatDateTime(createdAt);

  TransactionModel copyWith({
    String? id,
    String? userId,
    String? businessId,
    String? nomorTransaksi,
    String? clientTxId,
    double? total,
    double? dibayar,
    double? kembalian,
    String? metodePembayaran,
    String? status,
    String? syncError,
    DateTime? createdAt,
    List<TransactionItem>? items,
    String? cashierName,
  }) {
    return TransactionModel(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      businessId: businessId ?? this.businessId,
      nomorTransaksi: nomorTransaksi ?? this.nomorTransaksi,
      clientTxId: clientTxId ?? this.clientTxId,
      total: total ?? this.total,
      dibayar: dibayar ?? this.dibayar,
      kembalian: kembalian ?? this.kembalian,
      metodePembayaran: metodePembayaran ?? this.metodePembayaran,
      status: status ?? this.status,
      syncError: syncError ?? this.syncError,
      createdAt: createdAt ?? this.createdAt,
      items: items ?? this.items,
      cashierName: cashierName ?? this.cashierName,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'user_id': userId,
    'business_id': businessId,
    'nomor_transaksi': nomorTransaksi,
    'client_tx_id': clientTxId,
    'total': total,
    'dibayar': dibayar,
    'kembalian': kembalian,
    'metode_pembayaran': metodePembayaran,
    'status': status,
    'sync_error': syncError,
    'tanggal': createdAt.toUtc().toIso8601String(),
    'created_at': createdAt.toUtc().toIso8601String(),
    'cashier_name': cashierName,
    'items': items.map((i) => i.toMap()).toList(),
  };

  factory TransactionModel.fromMap(
    Map<String, dynamic> map, {
    List<TransactionItem> items = const [],
  }) {
    final total = (map['total'] as num?)?.toDouble() ?? 0.0;
    final kembalian = (map['kembalian'] as num?)?.toDouble() ?? 0.0;
    final dibayar =
        (map['dibayar'] as num?)?.toDouble() ??
        (map['bayar'] as num?)?.toDouble() ??
        (total + kembalian);
    final created = map['tanggal'] ?? map['created_at'];
    final resolvedItems = items.isNotEmpty
        ? items
        : (map['items'] is List
              ? (map['items'] as List)
                    .map(
                      (e) => TransactionItem.fromMap(
                        Map<String, dynamic>.from(e as Map),
                      ),
                    )
                    .toList()
              : const <TransactionItem>[]);

    return TransactionModel(
      id: map['id']?.toString() ?? '',
      userId: map['user_id']?.toString(),
      businessId: map['business_id']?.toString(),
      nomorTransaksi: map['nomor_transaksi']?.toString(),
      clientTxId: map['client_tx_id']?.toString(),
      total: total,
      dibayar: dibayar,
      kembalian: kembalian,
      metodePembayaran: map['metode_pembayaran']?.toString() ?? 'Tunai',
      status: map['status']?.toString() ?? 'berhasil',
      syncError: map['sync_error']?.toString(),
      createdAt: WibTime.parseUtc(created),
      items: resolvedItems,
      cashierName: map['cashier_name']?.toString(),
    );
  }
}

enum AppNotificationType {
  lowStock,
  outOfStock,
  offlinePending,
  syncFailed,
  syncSuccess,
  transactionInfo,
}

extension AppNotificationTypeX on AppNotificationType {
  String get wireValue => switch (this) {
    AppNotificationType.lowStock => 'low_stock',
    AppNotificationType.outOfStock => 'out_of_stock',
    AppNotificationType.offlinePending => 'offline_pending',
    AppNotificationType.syncFailed => 'sync_failed',
    AppNotificationType.syncSuccess => 'sync_success',
    AppNotificationType.transactionInfo => 'transaction_info',
  };

  bool get isOwnerOnly =>
      this == AppNotificationType.lowStock ||
      this == AppNotificationType.outOfStock;

  static AppNotificationType fromWire(String? raw) => switch (raw) {
    'low_stock' => AppNotificationType.lowStock,
    'out_of_stock' => AppNotificationType.outOfStock,
    'offline_pending' => AppNotificationType.offlinePending,
    'sync_failed' => AppNotificationType.syncFailed,
    'sync_success' => AppNotificationType.syncSuccess,
    _ => AppNotificationType.transactionInfo,
  };
}

class AppNotificationModel {
  final String id;
  final String businessId;
  final String recipientUserId;
  final String targetRole;
  final AppNotificationType type;
  final String title;
  final String body;
  final String dedupKey;
  final bool isRead;
  final DateTime createdAt;
  final bool isLocalOffline;
  final Map<String, dynamic> metadata;

  const AppNotificationModel({
    required this.id,
    required this.businessId,
    required this.recipientUserId,
    required this.targetRole,
    required this.type,
    required this.title,
    required this.body,
    required this.dedupKey,
    required this.isRead,
    required this.createdAt,
    this.isLocalOffline = false,
    this.metadata = const {},
  });

  AppNotificationModel copyWith({bool? isRead}) {
    return AppNotificationModel(
      id: id,
      businessId: businessId,
      recipientUserId: recipientUserId,
      targetRole: targetRole,
      type: type,
      title: title,
      body: body,
      dedupKey: dedupKey,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
      isLocalOffline: isLocalOffline,
      metadata: metadata,
    );
  }

  factory AppNotificationModel.fromMap(Map<String, dynamic> map) {
    final rawMeta = map['metadata'];
    return AppNotificationModel(
      id: map['id']?.toString() ?? '',
      businessId: map['business_id']?.toString() ?? '',
      recipientUserId: map['recipient_user_id']?.toString() ?? '',
      targetRole: map['target_role']?.toString() ?? 'cashier',
      type: AppNotificationTypeX.fromWire(map['type']?.toString()),
      title: map['title']?.toString() ?? '',
      body: map['body']?.toString() ?? '',
      dedupKey: map['dedup_key']?.toString() ?? '',
      isRead: map['is_read'] == true,
      createdAt: WibTime.parseUtc(map['updated_at'] ?? map['created_at']),
      isLocalOffline: false,
      metadata: rawMeta is Map
          ? Map<String, dynamic>.from(rawMeta)
          : const {},
    );
  }
}

