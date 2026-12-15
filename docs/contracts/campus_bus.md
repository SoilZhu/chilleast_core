# Campus Bus Contract

- **Gateway**: `CampusBusGateway` (`CampusBusGatewayImpl`)
- **Upstream**: `POST https://bus.jingzhixx.com/index.php/api/device/busGps` (public, no CAS/SSO cookies required)
- **Models**: `CampusBusSnapshot`, `CampusBusRawPoint`, `CampusBusVehicle`, `CampusBusStop`, `CampusBusRoute`, `CampusBusArrival`
- **Tracker**: `CampusBusTracker`
  - Projects GPS coordinates onto the 28-point HUNAU campus loop (`routes[0]` inner clockwise, `routes[1]` outer counter-clockwise).
  - Infers direction with hysteresis; keeps parked vehicles visible for `parkingLimitSeconds = 60` (1 minute) and offline vehicles grayed for `offlineLimitSeconds = 30` (30 seconds).
