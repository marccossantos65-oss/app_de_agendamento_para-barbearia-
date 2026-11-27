import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Customer history access. The callable derives the customer UID from Auth;
/// the live stream is scoped to the same authenticated UID in a private index.
class CustomerOrderHistoryService {
  CustomerOrderHistoryService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  Future<void> prepareHistory() async {
    if (_auth.currentUser == null) {
      throw StateError('Entre na sua conta para consultar os pedidos.');
    }
    await _functions.httpsCallable('syncCustomerOrderHistory').call();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchOwnOrders() {
    final customerUid = _auth.currentUser?.uid;
    if (customerUid == null) {
      return Stream.error(
        StateError('Entre na sua conta para consultar os pedidos.'),
      );
    }
    return _firestore
        .collection('customerOrders')
        .doc(customerUid)
        .collection('orders')
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots();
  }
}
