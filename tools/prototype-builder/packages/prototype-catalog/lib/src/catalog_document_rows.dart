import 'catalog_document_row.dart';
import 'catalog_document_rows_auth.dart';
import 'catalog_document_rows_realm.dart';
import 'catalog_document_rows_role.dart';
import 'catalog_document_rows_comm.dart';
import 'catalog_document_rows_net.dart';
import 'catalog_document_rows_conn.dart';
import 'catalog_document_rows_proto.dart';
import 'catalog_document_rows_hot.dart';
import 'catalog_document_rows_cfg.dart';
import 'catalog_document_rows_data.dart';
import 'catalog_document_rows_sched.dart';
import 'catalog_document_rows_exec.dart';
import 'catalog_document_rows_biz.dart';
import 'catalog_document_rows_err.dart';
import 'catalog_document_rows_log.dart';
import 'catalog_document_rows_obs.dart';
import 'catalog_document_rows_ext.dart';
import 'catalog_document_rows_def.dart';
import 'catalog_document_rows_build.dart';
import 'catalog_document_rows_test.dart';
import 'catalog_document_rows_deploy.dart';
import 'catalog_document_rows_recovery.dart';
import 'catalog_document_rows_identifier.dart';
import 'catalog_document_rows_secret.dart';
import 'catalog_document_rows_tool.dart';
import 'catalog_document_rows_gen.dart';
import 'catalog_document_rows_resource.dart';
import 'catalog_document_rows_game.dart';

final documentedCatalogRows = <String, CatalogDocRow>{
  ...documentedCatalogRowsAuth,
  ...documentedCatalogRowsRealm,
  ...documentedCatalogRowsRole,
  ...documentedCatalogRowsComm,
  ...documentedCatalogRowsNet,
  ...documentedCatalogRowsConn,
  ...documentedCatalogRowsProto,
  ...documentedCatalogRowsHot,
  ...documentedCatalogRowsCfg,
  ...documentedCatalogRowsData,
  ...documentedCatalogRowsSched,
  ...documentedCatalogRowsExec,
  ...documentedCatalogRowsBiz,
  ...documentedCatalogRowsErr,
  ...documentedCatalogRowsLog,
  ...documentedCatalogRowsObs,
  ...documentedCatalogRowsExt,
  ...documentedCatalogRowsDef,
  ...documentedCatalogRowsBuild,
  ...documentedCatalogRowsTest,
  ...documentedCatalogRowsDeploy,
  ...documentedCatalogRowsRecovery,
  ...documentedCatalogRowsIdentifier,
  ...documentedCatalogRowsSecret,
  ...documentedCatalogRowsTool,
  ...documentedCatalogRowsGen,
  ...documentedCatalogRowsResource,
  ...documentedCatalogRowsGame,
};
