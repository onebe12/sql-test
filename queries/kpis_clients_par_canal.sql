-- ============================================================
-- KPIs CLIENTS PAR CANAL (WEB / MAG / ENSEIGNE)
-- Version corrigée - flags par canal
-- ============================================================

DECLARE mois_analyse DATE DEFAULT DATE '2025-08-01';
DECLARE start_date DATE DEFAULT DATE_TRUNC(mois_analyse, MONTH);
DECLARE end_date DATE DEFAULT DATE_SUB(DATE_ADD(start_date, INTERVAL 1 MONTH), INTERVAL 1 DAY);
DECLARE window_start DATE DEFAULT DATE_SUB(start_date, INTERVAL 3 YEAR);

-- =========================
-- SOURCES TRANSACTIONNELLES
-- =========================
WITH
web AS (
  SELECT
    DATE_COMMANDE AS date_achat,
    NUM_CMDE_COMMERCIALE AS id_achat,
    CAST(ID_SOCLE_CLI AS INT64) AS id_socle_cli
  FROM `gl-zebaz-agregat-prod.ecom.ligne_commande`
  WHERE DATE_COMMANDE BETWEEN window_start AND end_date
    AND COD_SITE = '3004'
    AND CANAL_ENTREE NOT IN ('MPOS', 'RMKP')
    AND TYPE_TRANSACTION IN ('SFP', 'SFD')
),

mag AS (
  SELECT
    DATE_ACHAT AS date_achat,
    TRANSACTION_ID AS id_achat,
    ID_SOCLE_CLI AS id_socle_cli
  FROM `gl-zebaz-agregat-prod.tickets.ligne_transaction`
  WHERE DATE_ACHAT BETWEEN window_start AND end_date
    AND COD_BUBIS IN (1,2,5,23)
    AND ENSEIGNE_ACHAT = 'GL'
    AND CANAL_VENTE <> 'WEB'
    AND COD_SITE NOT IN ('3004')
    AND COD_GRP < 20
    AND COD_GRP <> 2
    AND FLAG_CLICK_COLLECT = '0'
    AND FLAG_SHIP_FROM_STORE = 0
    AND FLAG_NON_RETOUR = 1
    AND COD_ISO316612 = 'FR'
    AND ID_SOCLE_CLI IS NOT NULL
),

ens AS (
  SELECT * FROM web
  UNION ALL
  SELECT * FROM mag
),

-- =============================
-- FLAGS PAR CANAL (séparément)
-- =============================
flags_web AS (
  SELECT
    id_socle_cli,
    'WEB' AS canal,
    COUNT(DISTINCT IF(date_achat BETWEEN start_date AND end_date, id_achat, NULL)) AS achats_mois,
    MAX(IF(date_achat BETWEEN start_date AND end_date, 1, 0)) AS purchased_this_month,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 12 MONTH) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS is_active_12m,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 3 YEAR) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS is_active_3y,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 3 YEAR) AND DATE_SUB(start_date, INTERVAL 12 MONTH), 1, 0)) AS had_activity_12_to_3y
  FROM web
  GROUP BY id_socle_cli
),

flags_mag AS (
  SELECT
    id_socle_cli,
    'MAG' AS canal,
    COUNT(DISTINCT IF(date_achat BETWEEN start_date AND end_date, id_achat, NULL)) AS achats_mois,
    MAX(IF(date_achat BETWEEN start_date AND end_date, 1, 0)) AS purchased_this_month,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 12 MONTH) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS is_active_12m,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 3 YEAR) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS is_active_3y,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 3 YEAR) AND DATE_SUB(start_date, INTERVAL 12 MONTH), 1, 0)) AS had_activity_12_to_3y
  FROM mag
  GROUP BY id_socle_cli
),

flags_ens AS (
  SELECT
    id_socle_cli,
    'ENSEIGNE' AS canal,
    COUNT(DISTINCT IF(date_achat BETWEEN start_date AND end_date, id_achat, NULL)) AS achats_mois,
    MAX(IF(date_achat BETWEEN start_date AND end_date, 1, 0)) AS purchased_this_month,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 12 MONTH) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS is_active_12m,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 3 YEAR) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS is_active_3y,
    MAX(IF(date_achat BETWEEN DATE_SUB(start_date, INTERVAL 3 YEAR) AND DATE_SUB(start_date, INTERVAL 12 MONTH), 1, 0)) AS had_activity_12_to_3y
  FROM ens
  GROUP BY id_socle_cli
),

flags AS (
  SELECT * FROM flags_web
  UNION ALL
  SELECT * FROM flags_mag
  UNION ALL
  SELECT * FROM flags_ens
),

-- =================================================
-- EXCLUSIVITÉS & OMNICANALITÉ
-- =================================================
canal_activity AS (
  SELECT
    id_socle_cli,
    MAX(IF(canal = 'WEB' AND date_achat BETWEEN start_date AND end_date, 1, 0)) AS web_mois,
    MAX(IF(canal = 'MAG' AND date_achat BETWEEN start_date AND end_date, 1, 0)) AS mag_mois,
    MAX(IF(canal = 'WEB' AND date_achat BETWEEN DATE_SUB(start_date, INTERVAL 12 MONTH) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS web_12m,
    MAX(IF(canal = 'MAG' AND date_achat BETWEEN DATE_SUB(start_date, INTERVAL 12 MONTH) AND DATE_SUB(start_date, INTERVAL 1 DAY), 1, 0)) AS mag_12m
  FROM (
    SELECT id_socle_cli, date_achat, 'WEB' AS canal FROM web
    UNION ALL
    SELECT id_socle_cli, date_achat, 'MAG' AS canal FROM mag
  )
  GROUP BY id_socle_cli
),

exclusivites AS (
  SELECT
    id_socle_cli,
    IF(web_mois = 1 AND mag_mois = 0, 1, 0) AS exclu_web_mois,
    IF(mag_mois = 1 AND web_mois = 0, 1, 0) AS exclu_mag_mois,
    IF(web_mois = 1 AND mag_mois = 1, 1, 0) AS omni_mois,
    IF(web_12m = 1 AND mag_12m = 0, 1, 0) AS exclu_web_12m,
    IF(mag_12m = 1 AND web_12m = 0, 1, 0) AS exclu_mag_12m,
    IF(web_12m = 1 AND mag_12m = 1, 1, 0) AS omni_12m
  FROM canal_activity
),

-- ==========================================
-- CRM (personne)
-- ==========================================
personne AS (
  SELECT
    ID_SOCLE_CLI,
    DATE_TRUNC(DATE_ADD(date_ref, INTERVAL -1 MONTH), MONTH) AS month_start,
    CASE WHEN DAT_ADH_FID_ACTIVE IS NOT NULL THEN 1 ELSE 0 END AS top_fid,
    CODE_CIVILITE,
    CODE_POSTAL,
    CONTACTB_EMAIL_ENSG,
    CONTACTB_POSTALE_ENSG,
    CONTACTB_TEL_ENSG,
    POLITIQ_STATUTAIRE,
    ANNEE_NAISS
  FROM `gl-zebaz-agregat-prod.client.personne_histo`
  WHERE date_ref = DATE_ADD(end_date, INTERVAL 1 DAY)
),

crm AS (
  SELECT * FROM personne WHERE month_start = start_date
)

-- ============================================================
-- AGRÉGATION FINALE : tous les KPI
-- ============================================================
SELECT
  start_date AS month_start,
  f.canal,

  COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)) AS `# Clients`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(TRIM(c.CODE_CIVILITE)) IN ('MME','MLLE','MADAME','MRS','F','FEMME'), f.id_socle_cli, NULL)) AS `# Femmes`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(TRIM(c.CODE_CIVILITE)) IN ('MME','MLLE','MADAME','MRS','F','FEMME'), f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Femmes`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.top_fid = 1, f.id_socle_cli, NULL)) AS `# Clients Fid`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.top_fid = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Fid`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND (c.CONTACTB_EMAIL_ENSG = 1 OR c.CONTACTB_TEL_ENSG = 1 ), f.id_socle_cli, NULL)) AS `# Clients Contactables`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND (c.CONTACTB_EMAIL_ENSG = 1 OR c.CONTACTB_TEL_ENSG = 1 ), f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Contactables`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.CONTACTB_EMAIL_ENSG = 1, f.id_socle_cli, NULL)) AS `# Clients contactables - Email`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.CONTACTB_EMAIL_ENSG = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients contactables - Email`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.CONTACTB_TEL_ENSG = 1, f.id_socle_cli, NULL)) AS `# Clients contactables - Tel`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.CONTACTB_TEL_ENSG = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients contactables - Tel`,

  ROUND(
    AVG(IF(f.purchased_this_month = 1 AND c.ANNEE_NAISS BETWEEN 1930 AND EXTRACT(YEAR FROM start_date), EXTRACT(YEAR FROM start_date) - c.ANNEE_NAISS, NULL)),
    1
  ) AS `Age Moyen`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND NOT REGEXP_CONTAINS(COALESCE(c.CODE_POSTAL,''), r'^(75|77|78|91|92|93|94|95)'), f.id_socle_cli, NULL)) AS `# Clients - hors IDF`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND NOT REGEXP_CONTAINS(COALESCE(c.CODE_POSTAL,''), r'^(75|77|78|91|92|93|94|95)'), f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients - hors IDF`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(c.POLITIQ_STATUTAIRE) = 'CARTE_BLANCHE', f.id_socle_cli, NULL)) AS `# Clients - Carte Blanche`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(c.POLITIQ_STATUTAIRE) = 'CARTE_BLANCHE', f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients - Carte Blanche`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(c.POLITIQ_STATUTAIRE) = 'EXCEPTION', f.id_socle_cli, NULL)) AS `# Clients - Exception`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(c.POLITIQ_STATUTAIRE) = 'EXCEPTION', f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients - Exception`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(c.POLITIQ_STATUTAIRE) = 'PREMIUM', f.id_socle_cli, NULL)) AS `# Clients - Premium`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND UPPER(c.POLITIQ_STATUTAIRE) = 'PREMIUM', f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients - Premium`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.POLITIQ_STATUTAIRE IS NULL, f.id_socle_cli, NULL)) AS `# Clients - Essentiel`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND c.POLITIQ_STATUTAIRE IS NULL, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients - Essentiel`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.is_active_3y = 1, f.id_socle_cli, NULL)) AS `# Ancien Clients`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.is_active_3y = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Ancien Clients`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.is_active_3y = 0, f.id_socle_cli, NULL)) AS `# Nouveau Clients`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.is_active_3y = 0, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Nouveau Clients`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.is_active_12m = 1, f.id_socle_cli, NULL)) AS `# Clients Retenus`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.is_active_12m = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Retenus`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.had_activity_12_to_3y = 1 AND f.is_active_12m = 0, f.id_socle_cli, NULL)) AS `# Clients Reactivés 12M`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.had_activity_12_to_3y = 1 AND f.is_active_12m = 0, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Reactivés 12M`,

  COUNT(DISTINCT IF(f.is_active_12m = 1 AND f.purchased_this_month = 0, f.id_socle_cli, NULL)) AS `# Clients Perdus`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.is_active_12m = 1 AND f.purchased_this_month = 0, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.is_active_12m = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Perdus`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.achats_mois >= 2, f.id_socle_cli, NULL)) AS `# Clients Multi-Acheteurs`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND f.achats_mois >= 2, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Multi-Acheteurs`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.omni_mois = 1, f.id_socle_cli, NULL)) AS `# Clients Omnicanaux - Mois`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.omni_mois = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Omnicanaux - Mois`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.omni_12m = 1, f.id_socle_cli, NULL)) AS `# Clients Omnicanaux - 12M`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.omni_12m = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Omnicanaux - 12M`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_web_mois = 1, f.id_socle_cli, NULL)) AS `# Clients Exclu Web - Mois`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_web_mois = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Exclu Web - Mois`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_web_12m = 1, f.id_socle_cli, NULL)) AS `# Clients Exclu Web - 12M`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_web_12m = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Exclu Web - 12M`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_mag_mois = 1, f.id_socle_cli, NULL)) AS `# Clients Exclu Mag - Mois`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_mag_mois = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Exclu Mag - Mois`,

  COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_mag_12m = 1, f.id_socle_cli, NULL)) AS `# Clients Exclu Mag - 12M`,
  SAFE_DIVIDE(
    COUNT(DISTINCT IF(f.purchased_this_month = 1 AND e.exclu_mag_12m = 1, f.id_socle_cli, NULL)),
    NULLIF(COUNT(DISTINCT IF(f.purchased_this_month = 1, f.id_socle_cli, NULL)), 0)
  ) AS `% Clients Exclu Mag - 12M`
FROM flags f
LEFT JOIN exclusivites e USING(id_socle_cli)
LEFT JOIN crm c ON f.id_socle_cli = c.ID_SOCLE_CLI
GROUP BY start_date, f.canal
ORDER BY f.canal;
