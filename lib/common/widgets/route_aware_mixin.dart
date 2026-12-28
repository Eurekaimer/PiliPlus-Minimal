import 'package:flutter/widgets.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/src/extension_navigation.dart';
import 'package:get/get_navigation/src/routes/default_route.dart'
    show GetPageRoute;

final routeObserver = RouteObserver<GetPageRoute>();

mixin RouteAwareMixin<T extends StatefulWidget> on State<T>, RouteAware {
  bool get useRouteObserver => true;

  @override
  void initState() {
    super.initState();
    if (useRouteObserver && Get.routing.route is GetPageRoute) {
      routeObserver.subscribe(this, Get.routing.route as GetPageRoute);
    }
  }

  @override
  void dispose() {
    if (useRouteObserver) {
      routeObserver.unsubscribe(this);
    }
    super.dispose();
  }
}
