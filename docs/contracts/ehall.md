# One-Stop Service Hall (`ehall.hunau.edu.cn`)

- **Gateway**: `EhallGateway` (`lib/src/contracts/ehall_gateway.dart`)
- **Implementation**: `EhallGatewayImpl` (`lib/src/services/ehall_gateway_impl.dart`)
- **Shared Client**: `EhallRpcClient` (`lib/src/services/ehall_rpc_client.dart`, also reused by `EmailApplyGatewayImpl`)
- **Auth**: Chaoxing OAuth2 authorize redirect -> `/v2/mobile/access/userInfo/loginRelax` (`sid` cookie), coordinated via `SingleFlightCoordinator` with single retry on auth errors.
- **Request Signing**: `X-SR-A` header computed by `computeRelaxStamp(body, ts)` (`md5('jsonrpc: ' + jsonEncode(body)) + ts.toRadixString(16)`).

## RPC Endpoints

### Portal & Catalog
- `/v2/service/portal/hall/indexCount` — badge counts (`myLaunch.all`, `myLaunch.inhand`, `myLaunch.light`)
- `/v2/service/portal/business/listHot` — hot service list
- `/v2/service/portal/filterService/getFilterClassify` — service categories
- `/v2/service/portal/filterService/getFilterDepartment` — responsible departments with `count`
- `/v2/service/portal/hall/getServiceCatalogCard` — filter by `serviceclassify` or `responsible_department`

### Service Detail
- `/v2/workorder/serviceitem/card/getMobileCatalogById` — service metadata
- `/v2/workorder/serviceitem/card/havePower` — user eligibility boolean
- `/v2/workorder/serviceIntroduce/getAdditionalInfos` + `getAdditionalInfoContentList` — guide links

### Orders & Timeline
- `/v2/service/portal/workorderData/ongoingPage` — ongoing orders (`flow_status in-lookup ['0','1']`)
- `/v2/service/portal/workorderData/finishPage` — finished orders
- `/v2/workorder/data/officePage` — draft orders (`flow_status eq 'NEW'`)
- `/v2/workorder/data/getById` — order snapshot
- `/v2/workorder/orderConfig/getNodeByOrder` — current node id
- `/v2/workorder/view/form/getDetailFormConfig` — read-only detail form schema (`constructData`)
- `/v2/workorder/processDefine/getProcessPhaseComponent` — workflow progress phases
- `/v2/workorder/workorderactivelog/getActiveLog` — date-grouped activity log

### Dynamic Form Engine
- `/v2/cmdb/ci/id` — allocate new record UUID
- `/v2/workorder/orderConfig/getNodeByServiceCatalog` — initial node id
- `/v2/workorder/view/form/getNotRelationOrderForm` — `constructData.components` schema
- `/v2/workorder/action/list` — node actions (`提交` etc.)
- `/v2/workorder/formRule/getTriggerList` — rule trigger declarations (`init`, `fieldChange`, `submit`)
- `/v2/workorder/formRule/execute` — server-side rule patch (`fields`, `values`)
- `/v2/cmdb/meta/lookup/page` — options for `lookup` / `radiogroup`
- `/v2/cmdb/ci/tree` — lazy tree children for `referencetree`
- `/v2/workorder/orderConfig/getHandlerByDesc` — paginated user candidates for `userselector`
- `/v2/file/list` — list uploaded files by `instance = '<recordId>-<fieldName>'`
- `POST /rpc?method=/v2/file/upload` — multipart upload (`fileName='uploadFile'`, `instance`, `uploadFile`)
- `/v2/file/deleteById` — delete uploaded file by id
- `/v2/workorder/action/executeWithValidate` — submit with server-side validation
