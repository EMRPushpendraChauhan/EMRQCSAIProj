create or replace package body apps.xxgl_pursaleswro_ro_pkg as
   -- *******************************************************************
   --  Copyright (c) 2009 Emerson Electric Company
   --  This program contains proprietary and confidential information.
   --  All rights reserved except as may be permitted by prior
   --  written consent.
   --
   --
   --  File Name:   XXGL/11.5.0/admin/sql/XXGL_PURSALESWRO_RO_PKG.plb
   --  PVCS Spec:   BETSY:0A6810.A-PLB;3
   --
   --  Attribute Label:  Kintana Pkg# 200735
   --
   --  Description:
   --            Item 0A6810.A
   --
   --  Modification History:
   --            Revision 3 (IN STAGING)
   --              Updated:  24-MAR-2017 12:58:50      KINTP1
   --                Updated attribute(s)
   --              Created:  24-MAR-2017 11:09:01      SMONDAL
   --                RFC # 14122
   --              Updated:  24-MAR-2017 09:48:58      SMONDAL
   --                Updated attribute(s)
   --
   --            Revision 2 (IN STAGING)
   --              Updated:  21-MAR-2017 11:09:55      KINTP1
   --                Updated attribute(s)
   --              Created:  20-MAR-2017 11:36:48      SMONDAL
   --                RFC # 14122
   --              Updated:  20-MAR-2017 11:35:58      SMONDAL
   --                Updated attribute(s)
   --
   --            Revision 1 (IN INTEGRATION)
   --              Updated:  12-JAN-2017 08:45:45      KINTP1
   --                Updated attribute(s)
   --              Created:  12-JAN-2017 08:15:33      SMONDAL
   --                Initial revision.
   --
   --
   -- *******************************************************************
   --
   -- PROJECT              : EMR JFI Enhancement
   --
   -- APPLICATION          : EMR General Ledger
   --
   -- SCRIPT               : XXGL_PURSALESWRO_RO_PKG.plb
   --
   -- CREATED BY           : INFOSYS
   --
   -- CREATION DATE        : 30/NOV/2016
   --
   -- DESCRIPTION          : Package body for EMR Purchases and Sales Within RO
   --
   -- PARAMETERS           : NA
   --
   -- INPUTS               : NA
   --
   -- OUTPUTS              : o_chr_errbuf, o_num_retcode
   --
   -- PLATFORM - OS        : Solaris
   --
   -- PLATFORM - H/W       : Sun UltraSparc
   --
   -- DATABASE             : Oracle 10.2.0.6.0
   --
   -- APPS. RELEASE        : Oracle Applications 11.5.10.2
   --
   -- DEVELOPMENT AND MAINTAINENCE HISTORY
   --
   -- DATE           AUTHOR   DESCRIPTION
   -- -------------------------------------------------------------------
   -- 30/NOV/2016    INFOSYS   CREATED
   -- 31/JAN/2017    INFOSYS   Modified for adding prepayment invoices and removing 0 tax lines.
   -- 16/MAR/2017    INFOSYS   Modified for splitting Invoice Numbers
   -- 17/MAR/2017    INFOSYS   Added v_num_chk_tip for xml generation check for different partner type RFC # 14122
   -- 20/MAR/2017    INFOSYS   Commented view AP_UNAPPLY_PREPAYS_V for RFC # 14122 and added base tables
   -- 24/Mar/2017    INFOSYS   Added flv.tag in cursor cur_ar_ap_eu, cur_ar_ap_non_eu for fetching operation type from lookup.
   -- 15/JUN/2018    INFOSYS   Retrofitted the code for R12 upgrade.
   -- 04/Dec/2018    INFOSYS   Modified for IM2237159
   -- 19/Dec/2018    INFOSYS   Modified for IM2237159
   -- 18/Apr/2023    EMERSON   Modified for RFC WF0030117
   -- *******************************************************************
   --
   -- PREREQUISITES:
   --   The records should be present in the AR and AP Invoices table for required dates to be extracted.
   --
   -- POST SUCCESS:
   --   NAME            TYPE                    DESCRIPTION
   --   o_chr_errbuf   VARCHAR2                This parameter contains the 'Success',
   --                                           'Warning' Or 'Failure' description
   --
   --   o_num_retcode   NUMBER
   --                   Contains 0 for success
   --                   1 for warning
   --                   2 for error/failure
   --
   -- POST FAILURE:
   -- Resolution action for each custom error is specified in Log/Technical Specs
   -- For oracle errors, refer oracle technical manuals
   --
   -- *******************************************************************
   procedure xxgl_extract_details (
      o_chr_errbuf         out varchar2,
      o_num_retcode        out number,
      i_chr_comp_from      in varchar2,
      i_chr_comp_to        in varchar2,
      i_chr_period_name    in varchar2,
      i_chr_year           in varchar2,
      i_num_org_id         in number,
      i_chr_exclusion_date in date
   ) as
      v_num_org_id         number := fnd_profile.value('ORG_ID');
      v_num_set_of_books   number := fnd_profile.value('GL_SET_OF_BKS_ID');
      v_dte_start_date     date;
      v_dte_end_date       date;
      v_num_count          number := 0;
      v_chr_start_dd_mon   varchar2(10) := null;
      v_chr_end_dd_mon     varchar2(10) := null;
      v_chr_month          number;
      v_chr_d394_type      varchar2(20) := null;
      v_chr_email          varchar2(100) := null;
      v_chr_tax_payer_name varchar2(240) := null;
      v_chr_tax_payer_add  varchar2(300) := null;
      v_chr_tax_payer_tel  varchar2(30) := null;
      v_chr_tax_payer_fax  varchar2(30) := null;
      v_emr_vat_num        financials_system_parameters.vat_registration_num%type;
      v_chr_trx_ser_code   varchar2(50) := null;
      v_num_tot_inv        number := 0;
      v_chr_year           number := 0;
      v_num_start          number := 0;
      v_num_end            number := 0;
      v_num_var            v_tbl_num_array;
      v_num_chk_tip        number := 0;

      -- Below section is added to find the Credit Memos
      cursor cur_ar_cred_memo (
         i_dte_start_date date,
         i_dte_end_date   date
      ) is
      select trx_number
        from ra_customer_trx rct,
             ra_customer_trx_lines rctl,
             fnd_lookup_values flv1,
             zx_rates_b ar_tax, --Added for R12 retrofitment
             fnd_lookup_values flv,
             ra_cust_trx_types rctt
       where rct.customer_trx_id = rctl.customer_trx_id
         and rct.cust_trx_type_id = rctt.cust_trx_type_id
         and rctt.type = flv.description
         and rctt.name = flv.tag
         and rct.trx_date between i_dte_start_date and i_dte_end_date
                  --AND SUBSTR (flv1.meaning, 5) = ar_tax.tax_code
         and substr(
         flv1.meaning,
         5
      ) = ar_tax.tax_rate_code --Added for R12 retrofitment
         and flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
         and flv1.language = userenv('lang')
         and nvl(
         flv1.enabled_flag,
         'N'
      ) = 'Y'
         and sysdate between nvl(
         flv1.start_date_active,
         sysdate
      ) and nvl(
         flv1.end_date_active,
         sysdate
      )
         and flv1.tag = 'L'
         and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
         and flv.language = userenv('lang')
         and nvl(
         flv.enabled_flag,
         'N'
      ) = 'Y'
         and sysdate between nvl(
         flv.start_date_active,
         sysdate
      ) and nvl(
         flv.end_date_active,
         sysdate
      )
         and flv.lookup_code like 'CREDIT_MEMO%'
                  --AND AR_TAX.VAT_TAX_ID = rctl.VAT_TAX_ID
         and ar_tax.tax_rate_id = rctl.vat_tax_id --Added for R12 retrofitment
         and trunc(sysdate) between nvl(
         ar_tax.effective_from,
         trunc(sysdate)
      ) and nvl(
         ar_tax.effective_to,
         trunc(sysdate)
      ) --Added for R12 retrofitment
       group by rctl.customer_trx_id,
                trx_number
      having sum(revenue_amount) < 0;

      -- Below cursor is added to find the first transaction number of the year
      cursor cur_ar_yr_det (
         p_chr_year varchar2
      ) is
      select min(trx_number) trx_number
        from ra_customer_trx rct,
             fnd_lookup_values flv               --,
            --ra_customer_trx_lines rctl,
            -- fnd_lookup_values flv1
       where 1 = 1
         and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                  --AND rct.customer_trx_id = rctl.customer_trx_id
         and flv.language = userenv('lang')
         and flv.description = 'TRX_SERIAL'
         and nvl(
         flv.enabled_flag,
         'N'
      ) = 'Y'
         and sysdate between nvl(
         flv.start_date_active,
         sysdate
      ) and nvl(
         flv.end_date_active,
         sysdate
      )
                  --AND flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
                  --AND flv1.language = USERENV ('lang')
                  --AND NVL (flv1.enabled_flag, 'N') = 'Y'
                  -- AND SYSDATE BETWEEN NVL (flv1.start_date_active, SYSDATE) AND NVL (flv1.end_date_active, SYSDATE)
                  -- AND flv1.tag = 'L'
                  --AND SUBSTR (flv1.meaning, 5) = ar_tax.tax_code
                  --AND AR_TAX.VAT_TAX_ID = rctl.VAT_TAX_ID
         and trunc(trx_date) >= to_date('01-jan-' || p_chr_year,
        'dd-mon-yyyy')
         and trunc(trx_date) < to_date('01-Jan-'
                                       ||(to_number(p_chr_year) + 1),
        'dd-mon-yyyy')
         and trx_number like flv.tag
       group by flv.meaning
       order by flv.meaning;

      -- Below cursor is added to find the transaction series of the month
      cursor cur_ar_month_det (
         i_dte_start_date date,
         i_dte_end_date   date
      ) is
      select meaning,
             rtrim(
                xmlagg(xmlelement(
                   e,
                   trx_number,
                       ','
                ).extract('//text()')
                    order by trx_number
                ).getclobval(),
                ','
             ) as data
        from (
         select distinct flv.meaning,
                         rct.trx_number -- MIN (trx_number) min_trx_num,
                       --MAX (trx_number) max_trx_num
           from ra_customer_trx rct,
                fnd_lookup_values flv,
                ra_customer_trx_lines rctl,
                zx_rates_b ar_tax, --Added for R12 retrofitment
                           --ra_cust_trx_types rctt,
                fnd_lookup_values flv1
          where 1 = 1
            and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
            and flv.language = userenv('lang')
            and flv.description = 'TRX_SERIAL'
            and nvl(
            flv.enabled_flag,
            'N'
         ) = 'Y'
            and sysdate between nvl(
            flv.start_date_active,
            sysdate
         ) and nvl(
            flv.end_date_active,
            sysdate
         )
            and rct.customer_trx_id = rctl.customer_trx_id
                           -- AND rct.cust_trx_type_id = rctt.cust_trx_type_id
                           -- AND rctt.TYPE = 'INV'
            and flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
            and flv1.language = userenv('lang')
            and nvl(
            flv1.enabled_flag,
            'N'
         ) = 'Y'
            and sysdate between nvl(
            flv1.start_date_active,
            sysdate
         ) and nvl(
            flv1.end_date_active,
            sysdate
         )
            and flv1.tag = 'L'
                            --AND SUBSTR (flv1.meaning, 5) = ar_tax.tax_code
            and substr(
            flv1.meaning,
            5
         ) = ar_tax.tax_rate_code  --Added for R12 retrofitment
                            --AND AR_TAX.VAT_TAX_ID = rctl.VAT_TAX_ID
            and ar_tax.tax_rate_id = rctl.vat_tax_id --Added for R12 retrofitment
            and trunc(sysdate) between nvl(
            ar_tax.effective_from,
            trunc(sysdate)
         ) and nvl(
            ar_tax.effective_to,
            trunc(sysdate)
         ) --Added for R12 retrofitment
            and trx_date between i_dte_start_date and i_dte_end_date
            and trx_number like flv.tag
                   --GROUP BY flv.meaning
          order by flv.meaning,
                   trx_number
      )
       group by meaning;

      -- Below cursor is being used to fetch Tax details for section 4.1 in D394
      cursor cur_ap_details (
         p_num_set_of_books   number,
         p_chr_exclusion_date date,
         i_dte_start_date     date,
         i_dte_end_date       date,
         p_chr_comp_from      varchar2,
         p_chr_comp_to        varchar
      ) is
           /* Original 11i Query
           Start of Comment
           SELECT ROUND (
                     SUM (
                        NVL (ael.accounted_dr, 0) - NVL (ael.accounted_cr, 0)),
                     0)
                     tax_amount,
                  ap_tax.tax_rate
             FROM         --fnd_lookup_values flv, -- commented on 31-Jan-2017
                 ap_accounting_events aae,
                  ap_ae_headers aeh,
                  ap_ae_lines ael,
                  ap_invoices inv,
                  ap_invoice_distributions invd,
                  gl_code_combinations glcc,
                  gl_sets_of_books glsb,
                  po_vendors pov,
                  po_vendor_sites povs,
                  AP_TAX_CODES AP_TAX,
                  AP_PAYMENT_SCHEDULES aps             -- Added on 31-Jan-2017
            WHERE 1 = 1
            --End of Comment*/
            /* flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                        AND flv.description = 'PAID_VAT_TAX_CAL'
                        AND flv.language = USERENV ('lang')
                        AND NVL (flv.enabled_flag, 'N') = 'Y'
                        AND SYSDATE BETWEEN NVL (flv.start_date_active, SYSDATE)
                        AND NVL (flv.end_date_active, SYSDATE)
                        AND flv.tag = ap_tax.tax_rate */
                       /* Start of Comment
                       AND aps.invoice_id = inv.invoice_id -- Added on 31-Jan-2017
                  AND (AP_INVOICE_PAYMENTS_PKG.GET_PAID_DATE (inv.INVOICE_ID,
                                                              APS.PAYMENT_NUM) BETWEEN i_dte_start_date
                                                                                   AND i_dte_end_date
                       OR 1 IN
                             (SELECT 1 -- added the below query on 20-Mar-2017 to fetch prepayments RFC 14122
                                FROM AP_INVOICES AI,
                                     AP_INVOICE_DISTRIBUTIONS AID1,
                                     AP_INVOICE_DISTRIBUTIONS AID2
                               WHERE     AID1.PREPAY_DISTRIBUTION_ID = AID2.INVOICE_DISTRIBUTION_ID
                                     AND AI.INVOICE_ID = AID2.INVOICE_ID
                                     AND AID1.AMOUNT < 0
                                     AND NVL (AID1.REVERSAL_FLAG, 'N') != 'Y'
                                     AND AID1.LINE_TYPE_LOOKUP_CODE = 'PREPAY'
                                     AND AID1.invoice_id = inv.invoice_id
                                     and aid1.accounting_date between i_dte_start_date
                                                                  AND i_dte_end_date)) --End of Comment*/
                              -- commented below on 20-Mar-2017
                              /*SELECT 1
                                FROM AP_UNAPPLY_PREPAYS_V aupv
                               WHERE aupv.invoice_id = inv.invoice_id
                                     AND aupv.accounting_date BETWEEN i_dte_start_date
                                                                  AND i_dte_end_date)) -- Added on 31-Jan-2017 */
                   /* Start of Comment
                  AND ap_tax.name LIKE '%PAID%'        -- added on 31-Jan-2017
                  AND aae.accounting_event_id = aeh.accounting_event_id
                  AND AP_TAX.TAX_ID = INVD.TAX_CODE_ID
                  AND aeh.ae_header_id = ael.ae_header_id
                  AND aeh.gl_transfer_flag = 'Y'
                  AND ael.source_table = 'AP_INVOICE_DISTRIBUTIONS'
                  AND inv.invoice_id = invd.invoice_id
                  AND ael.source_id = invd.invoice_distribution_id
                  AND invd.line_type_lookup_code = 'TAX'
                  AND aeh.set_of_books_id = glsb.set_of_books_id
                  AND aeh.set_of_books_id = p_num_set_of_books
                  --AND aae.accounting_date BETWEEN i_dte_start_date AND i_dte_end_date -- commented on 31-jan-2017
                  AND aae.accounting_date >=
                         NVL (p_chr_exclusion_date, aae.accounting_date)
                  AND ael.code_combination_id = glcc.code_combination_id
                  AND glcc.chart_of_accounts_id = glsb.chart_of_accounts_id
                  AND glcc.segment1 BETWEEN NVL (p_chr_comp_from, '0000')
                                        AND NVL (p_chr_comp_to, 'ZZZZ')
                  AND inv.vendor_id = pov.vendor_id
                  AND pov.vendor_id = povs.vendor_id
                  AND inv.vendor_site_id = povs.vendor_site_id
                  AND NVL (povs.country, '~') = 'RO'
                  AND POV.VENDOR_TYPE_LOOKUP_CODE <> 'EMPLOYEE'
                  AND NOT EXISTS
                             (SELECT 1
                                FROM po_vendors pov1
                               WHERE pov1.vendor_id = pov.vendor_id
                                     AND pov1.vendor_type_lookup_code =
                                            'Internal')
                  AND NOT EXISTS
                             (SELECT 1
                                FROM ap_lookup_codes alc1
                               WHERE alc1.lookup_type = 'INVOICE TYPE'
                                     AND alc1.lookup_code =
                                            inv.invoice_type_lookup_code
                                     AND alc1.displayed_field IN
                                            ('Expense Report',
                                             'Withholding Tax'))
         GROUP BY invd.line_type_lookup_code, AP_TAX.tax_rate; --End of Comment*/

--
-- Query Retrofitted for R12 Upgrade.
--
      select round(
         sum(nvl(
            aid.base_amount,
            ail.amount
         )),
         0
      ) tax_amount,
             zid.tax_rate
        from ap_invoices ai,
             ap_invoice_lines ail,
             ap_invoice_distributions aid,
             ap_payment_schedules aps,
             zx_rec_nrec_dist zid,
             ap_suppliers pov,
             ap_supplier_sites povs,
             gl_code_combinations glcc
       where ai.invoice_id = aps.invoice_id
         and ap_invoice_payments_pkg.get_paid_date(
         ai.invoice_id,
         aps.payment_num
      ) between i_dte_start_date and i_dte_end_date
         and aps.org_id = v_num_org_id
         and ail.invoice_id = ai.invoice_id
         and ail.line_number = aid.invoice_line_number
         and ai.invoice_id = aid.invoice_id
         and ail.tax_classification_code like '%PAID'
         and aid.line_type_lookup_code like '%TAX%'
     --AND ai.invoice_amount <> 0
         and zid.application_id = 200
         and zid.entity_code = 'AP_INVOICES'
         and zid.event_class_code in ( 'STANDARD INVOICES',
                                       'PREPAYMENT INVOICES',
                                       'EXPENSE REPORTS' )
         and zid.trx_id = ai.invoice_id
         and zid.summary_tax_line_id = aid.summary_tax_line_id
         and zid.rec_nrec_tax_dist_id = aid.detail_tax_dist_id
         and ai.vendor_id = pov.vendor_id
         and pov.vendor_id = povs.vendor_id
         and ai.vendor_site_id = povs.vendor_site_id
         and nvl(
         povs.country,
         '~'
      ) = 'RO'
         and pov.vendor_type_lookup_code <> 'EMPLOYEE'
         and aid.accounting_date >= nvl(
         p_chr_exclusion_date,
         ail.accounting_date
      )
         and glcc.code_combination_id = aid.dist_code_combination_id
         and glcc.segment1 between nvl(
         p_chr_comp_from,
         '0000'
      ) and nvl(
         p_chr_comp_to,
         'ZZZZ'
      )
         and not exists (
         select 1
           from apps.ap_suppliers pov1
          where pov1.vendor_id = pov.vendor_id
            and pov1.vendor_type_lookup_code = 'Internal'
      )
         and not exists (
         select 1
           from apps.ap_lookup_codes alc1
          where alc1.lookup_type = 'INVOICE TYPE'
            and alc1.lookup_code = ai.invoice_type_lookup_code
            and alc1.displayed_field in ( 'Expense Report',
                                          'Withholding Tax' )
      )
       group by zid.tax_rate;


      -- Below cursor is being used to fetch the AR/AP Invoice details grouped by Operator Name and VAT rate
      cursor cur_ar_ap_details (
         p_num_set_of_books   number,
         p_chr_exclusion_date date,
         i_dte_start_date     date,
         i_dte_end_date       date,
         p_chr_comp_from      varchar2,
         p_chr_comp_to        varchar
      ) is
      select operator_id_dummy,
             operator_name,
             vat_reg_num,
             operation_type,
             ar_join_col,
             count(distinct inv_num) count_inv,
             sum(decode(
                line_type,
                'ITEM',
                tax_base,
                'LINE',
                tax_base,
                'TAX',
                0
             )) line_total,
             sum(decode(
                line_type,
                'ITEM',
                0,
                'LINE',
                0,
                'TAX',
                tax_base
             )) tax_total,
             tax_rate
        from (
         select trx.bill_to_customer_id operator_id_dummy,
                hp.party_name operator_name,
                hp.tax_reference vat_reg_num,
                'L ' operation_type,
                1 ar_join_col,
                trx.trx_number inv_num,
                lines.line_type,
                round(
                   sum(nvl(
                      decode(
                         ctlgd.account_class,
                         'REC',
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            -nvl(
                               ctlgd.acctd_amount,
                               0
                            ),
                            null
                         ),
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            null,
                            nvl(
                               ctlgd.acctd_amount,
                               0
                            )
                         )
                      ),
                      0
                   ) - nvl(
                      decode(
                         ctlgd.account_class,
                         'REC',
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            null,
                            nvl(
                               ctlgd.acctd_amount,
                               0
                            )
                         ),
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            -nvl(
                               ctlgd.acctd_amount,
                               0
                            ),
                            null
                         )
                      ),
                      0
                   )),
                   0
                ) tax_base,
                ar_tax.percentage_rate tax_rate  --Added for R12 retrofitment
           from ra_cust_trx_line_gl_dist ctlgd,
                ra_customer_trx trx,
                ra_customer_trx_lines lines,
                gl_code_combinations glcc,
                apps.gl_ledgers glsb, --Added for R12 Upgrade
                hz_parties hp,
                hz_party_sites hps,
                hz_cust_accounts hca,
                hz_cust_acct_sites hcas,
                hz_cust_site_uses hcsu,
                hz_locations hl,
                ar_lookups al_class,
                zx_rates_b ar_tax  --Added for R12 retrofitment
          where trx.customer_trx_id = lines.customer_trx_id
            and trx.customer_trx_id = ctlgd.customer_trx_id
            and ar_tax.tax_rate_id = lines.vat_tax_id --Added for R12 retrofitment
            and lines.customer_trx_line_id = ctlgd.customer_trx_line_id
            and ctlgd.gl_date between i_dte_start_date and i_dte_end_date
            and ctlgd.gl_posted_date is not null
            and trx.complete_flag = 'Y'
            and ctlgd.gl_date >= nvl(
            p_chr_exclusion_date,
            ctlgd.gl_date
         )
            and ctlgd.code_combination_id = glcc.code_combination_id
            and ctlgd.set_of_books_id = glsb.ledger_id --glsb.set_of_books_id --Modified/Commented for R12 Upgrade
            and glcc.chart_of_accounts_id = glsb.chart_of_accounts_id
            and glcc.segment1 between nvl(
            p_chr_comp_from,
            '0000'
         ) and nvl(
            p_chr_comp_to,
            'ZZZZ'
         )
            and ctlgd.set_of_books_id = p_num_set_of_books
            and hca.party_id = hp.party_id
            and hps.party_id = hp.party_id
            and hps.party_site_id = hcas.party_site_id
            and hcsu.cust_acct_site_id = hcas.cust_acct_site_id
            and hps.location_id = hl.location_id
            and nvl(
            hl.country,
            '~'
         ) = 'RO'
            and hca.cust_account_id = trx.bill_to_customer_id
            and hcsu.site_use_id = trx.bill_to_site_use_id
            and al_class.lookup_type = 'AUTOGL_TYPE'
            and al_class.lookup_code = ctlgd.account_class
            and ( ( al_class.meaning = 'Revenue' )
             or ( lines.line_type = 'TAX' ) )
          group by trx.bill_to_customer_id,
                   hp.party_name,
                   hp.tax_reference,
                   'L',
                   1,
                   trx.trx_number,
                   lines.line_type,
                   ar_tax.percentage_rate  --Added for R12 retrofitment
         having round(
            sum(nvl(
               decode(
                  ctlgd.account_class,
                  'REC',
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     -nvl(
                        ctlgd.acctd_amount,
                        0
                     ),
                     null
                  ),
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     null,
                     nvl(
                        ctlgd.acctd_amount,
                        0
                     )
                  )
               ),
               0
            ) - nvl(
               decode(
                  ctlgd.account_class,
                  'REC',
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     null,
                     nvl(
                        ctlgd.acctd_amount,
                        0
                     )
                  ),
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     -nvl(
                        ctlgd.acctd_amount,
                        0
                     ),
                     null
                  )
               ),
               0
            )),
            0
         ) <> 0
         union all
         select vendor_id,
                vendor_name,
                vat_registration_num,
                operation_type,
                1,
                invoice_num,
                case
                   when line_type_lookup_code in ( 'ITEM',
                                                   'ACCRUAL' ) then
                      'ITEM'
                   when line_type_lookup_code like '%TAX%' then
                      'TAX'
                   else
                      null
                end line_type_lookup_code,
                round(
                   sum(amount),
                   0
                ) amount,
                tax_rate
           from (
            select ap_invoice_main.*,
                   decode(
                      flv.description,
                      'PURCHASE_TAXCODE',
                      'A',
                      'PURCHASE_OFFSET_TAXCODE',
                      'C',
                      'PAID_VAT_SYS_TAXCODE',
                      'AI'
                   ) operation_type
              from (
               select aps.vendor_id,
                      aps.vendor_name,
                      ass.vat_registration_num,
                      ai.invoice_num,
                      ail.line_type_lookup_code,
                      ( nvl(
                         ail.base_amount,
                         ail.amount
                      ) + nvl(
                         (
                            select nvl(
                               ail1.base_amount,
                               ail1.amount
                            )
                              from apps.ap_invoice_distributions ail1
                             where ail1.invoice_id = ai.invoice_id
                               and ail1.line_type_lookup_code = 'ERV'
                               and ail1.invoice_line_number = ap_lines.line_number
                         ),
                         0
                      ) ) amount,
                      ail.summary_tax_line_id,
                      ail.detail_tax_dist_id,
                      ail.charge_applicable_to_dist_id,
                      ail.invoice_distribution_id,
                      round(     --added for HPSM#IM2237159
                         nvl(
                            case
                               when ail.line_type_lookup_code like '%TAX%' then
                                  (
                                     select tax_rate
                                       from zx_rec_nrec_dist zid,
                                            fnd_lookup_values flv
                                      where zid.application_id = 200
                                        and zid.entity_code = 'AP_INVOICES'
                                        and zid.event_class_code in('STANDARD INVOICES',
                                                                    'PREPAYMENT INVOICES',
                                                                    'EXPENSE REPORTS')
                                        and zid.trx_id = ai.invoice_id
                                        and zid.summary_tax_line_id = ail.summary_tax_line_id
                                        and zid.rec_nrec_tax_dist_id = ail.detail_tax_dist_id
                                        and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                        and flv.language = userenv('lang')
                                        and nvl(
                                        flv.enabled_flag,
                                        'N'
                                     ) = 'Y'
                                        and sysdate between nvl(
                                        flv.start_date_active,
                                        sysdate
                                     ) and nvl(
                                        flv.end_date_active,
                                        sysdate
                                     )
                                        and flv.description in('PURCHASE_TAXCODE',
                                                               'PURCHASE_OFFSET_TAXCODE',
                                                               'PAID_VAT_SYS_TAXCODE')
                                        and zid.tax_rate_code = substr(
                                        flv.lookup_code,
                                        5
                                     )
                                        and rownum = 1
                                  )
                               when ail.line_type_lookup_code not like '%TAX%' then
                                  (
                                     select tax_rate
                                       from zx_rec_nrec_dist zid,
                                            apps.ap_invoice_distributions aid,
                                            fnd_lookup_values flv
                                      where zid.application_id = 200
                                        and zid.entity_code = 'AP_INVOICES'
                                        and zid.event_class_code in('STANDARD INVOICES',
                                                                    'PREPAYMENT INVOICES',
                                                                    'EXPENSE REPORTS')
                                        and zid.trx_id = ai.invoice_id
                                        and zid.summary_tax_line_id = aid.summary_tax_line_id
                                        and zid.rec_nrec_tax_dist_id = aid.detail_tax_dist_id
                                        and aid.charge_applicable_to_dist_id = ail.invoice_distribution_id
                                        and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                        and flv.language = userenv('lang')
                                        and nvl(
                                        flv.enabled_flag,
                                        'N'
                                     ) = 'Y'
                                        and sysdate between nvl(
                                        flv.start_date_active,
                                        sysdate
                                     ) and nvl(
                                        flv.end_date_active,
                                        sysdate
                                     )
                                        and flv.description in('PURCHASE_TAXCODE',
                                                               'PURCHASE_OFFSET_TAXCODE',
                                                               'PAID_VAT_SYS_TAXCODE')
                                        and zid.tax_rate_code = substr(
                                        flv.lookup_code,
                                        5
                                     )
                                        and rownum = 1
                                  )
                               else
                                  null
                            end,
                            (
                               select percentage_rate
                                 from zx_rates_b
                                where tax_rate_code = ap_lines.tax_classification_code
                                  and tax_class = 'INPUT'
                                  and active_flag = 'Y'
                                  and sysdate between effective_from and nvl(
                                  effective_to,
                                  sysdate
                               )
                                  and rownum = 1
                            )
                         ),
                         0
                      ) tax_rate,
                      nvl(
                         case
                            when ail.line_type_lookup_code like '%TAX%' then
                               (
                                  select tax_rate_code
                                    from zx_rec_nrec_dist zid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = ail.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = ail.detail_tax_dist_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            when ail.line_type_lookup_code not like '%TAX%' then
                               (
                                  select tax_rate_code
                                    from zx_rec_nrec_dist zid,
                                         apps.ap_invoice_distributions aid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = aid.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = aid.detail_tax_dist_id
                                     and aid.charge_applicable_to_dist_id = ail.invoice_distribution_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            else
                               null
                         end,
                         ap_lines.tax_classification_code
                      ) tax_rate_code
                 from apps.ap_invoices ai,
                      apps.ap_invoice_lines ap_lines,
                      apps.ap_suppliers aps,
                      apps.ap_supplier_sites ass,
                      apps.ap_invoice_distributions ail,
                      xla_transaction_entities xte, --Added as per RFC WF0030117
                      xla_events aae,--Added as per RFC WF0030117
                      xla_ae_headers aeh, --Added as per RFC WF0030117
                      gl_code_combinations glcc
                where ai.invoice_id = ail.invoice_id
                  and ai.vendor_site_id = ass.vendor_site_id (+)
                  and aps.vendor_id = ass.vendor_id
                  and ai.vendor_id = aps.vendor_id
                  and ai.vendor_id = ass.vendor_id
                  and ( ail.line_type_lookup_code in ( 'ITEM',
                                                       'ACCRUAL' )
                   or ( ail.line_type_lookup_code like '%TAX%' ) )
                  and ap_lines.invoice_id = ai.invoice_id
                  and ap_lines.invoice_id = ail.invoice_id
                  and ap_lines.line_number = ail.invoice_line_number
                  and ai.org_id = ap_lines.org_id
                  and ap_lines.org_id = ail.org_id
                  and xte.application_id = 200
                  and aeh.application_id = 200
                  and aae.application_id = 200
                  and xte.entity_code = 'AP_INVOICES'
                  and xte.ledger_id = ai.set_of_books_id
                  and nvl(
                  xte.source_id_int_1,
                  -99
               ) = ai.invoice_id
                  and aae.entity_id = xte.entity_id
                  and aae.event_id = aeh.event_id
                  and aae.event_type_code in ( 'INVOICE VALIDATED',
                                               'CREDIT MEMO VALIDATED' )
                  and aeh.gl_transfer_status_code = 'Y'
                  and ail.accounting_date between i_dte_start_date and i_dte_end_date
                  and ail.accounting_date >= nvl(
                  p_chr_exclusion_date,
                  ail.accounting_date
               )
                  and nvl(
                  ass.country,
                  '~'
               ) = 'RO'
                  and upper(aps.vendor_type_lookup_code) not in ( 'EMPLOYEE',
                                                                  'INTERNAL' )
                  and glcc.code_combination_id = ail.dist_code_combination_id
                  and glcc.segment1 between nvl(
                  p_chr_comp_from,
                  '0000'
               ) and nvl(
                  p_chr_comp_to,
                  'ZZZZ'
               )
                  and not exists (
                  select 1
                    from apps.ap_lookup_codes alc1
                   where alc1.lookup_type = 'INVOICE TYPE'
                     and alc1.lookup_code = ai.invoice_type_lookup_code
                     and alc1.displayed_field in ( 'Expense Report',
                                                   'Withholding Tax' )
               )
            ) ap_invoice_main,
                   fnd_lookup_values flv
             where flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
               and flv.language = userenv('lang')
               and nvl(
               flv.enabled_flag,
               'N'
            ) = 'Y'
               and sysdate between nvl(
               flv.start_date_active,
               sysdate
            ) and nvl(
               flv.end_date_active,
               sysdate
            )
               and flv.description in ( 'PURCHASE_TAXCODE',
                                        'PURCHASE_OFFSET_TAXCODE',
                                        'PAID_VAT_SYS_TAXCODE' )
               and ap_invoice_main.tax_rate_code = substr(
               flv.lookup_code,
               5
            )
         ) ap_invoices
          group by vendor_id,
                   vendor_name,
                   vat_registration_num,
                   operation_type,
                   1,
                   invoice_num,
                   line_type_lookup_code,
                   tax_rate
      )
       group by operator_id_dummy,
                operator_name,
                vat_reg_num,
                operation_type,
                ar_join_col,
                  -- count_inv,
                tax_rate
      having sum(decode(
         line_type,
         'ITEM',
         0,
         'LINE',
         0,
         'TAX',
         tax_base
      )) <> 0
       order by tax_rate desc,
                operator_name asc;

      cursor cur_ar_ap_eu (
         p_num_set_of_books   number,
         p_chr_exclusion_date date,
         i_dte_start_date     date,
         i_dte_end_date       date,
         p_chr_comp_from      varchar2,
         p_chr_comp_to        varchar
      ) is
      select operator_id_dummy,
             operator_name,
             vat_reg_num,
             operation_type,
             ar_join_col,
             count(distinct inv_num) count_inv,
                  --count_inv,
                  --LINE_TYPE ,
             sum(decode(
                line_type,
                'ITEM',
                tax_base,
                'LINE',
                tax_base,
                'TAX',
                0
             )) line_total,
             sum(decode(
                line_type,
                'ITEM',
                0,
                'LINE',
                0,
                'TAX',
                tax_base
             )) tax_total,
             tax_rate
        from (  -------------------------------------------------------------
                     --AR Invoices
                     -------------------------------------------------------------
         select trx.bill_to_customer_id operator_id_dummy,
                hp.party_name operator_name,
                hp.tax_reference vat_reg_num,
                'L ' operation_type,
                1 ar_join_col,
                trx.trx_number inv_num,
                            --COUNT (DISTINCT trx.trx_number) count_inv, -- Added on 10-Jan-2017
                lines.line_type,
                round(
                   sum(nvl(
                      decode(
                         ctlgd.account_class,
                         'REC',
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            -nvl(
                               ctlgd.acctd_amount,
                               0
                            ),
                            null
                         ),
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            null,
                            nvl(
                               ctlgd.acctd_amount,
                               0
                            )
                         )
                      ),
                      0
                   ) - nvl(
                      decode(
                         ctlgd.account_class,
                         'REC',
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            null,
                            nvl(
                               ctlgd.acctd_amount,
                               0
                            )
                         ),
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            -nvl(
                               ctlgd.acctd_amount,
                               0
                            ),
                            null
                         )
                      ),
                      0
                   )),
                   0
                ) tax_base,
                ar_tax.percentage_rate tax_rate
           from ra_cust_trx_line_gl_dist ctlgd,
                ra_customer_trx trx,
                ra_customer_trx_lines lines,
                gl_code_combinations glcc,
                            --gl_sets_of_books glsb, --Commented for R12 Upgrade
                apps.gl_ledgers glsb,  --Added for R12 Upgrade
                hz_parties hp,
                hz_party_sites hps,
                hz_cust_accounts hca,
                hz_cust_acct_sites hcas,
                hz_cust_site_uses hcsu,
                hz_locations hl,
                ar_lookups al_class,
                zx_rates_b ar_tax --Added for R12 retrofitment
          where trx.customer_trx_id = lines.customer_trx_id
            and trx.customer_trx_id = ctlgd.customer_trx_id
                            --AND AR_TAX.VAT_TAX_ID = LINES.VAT_TAX_ID
            and ar_tax.tax_rate_id = lines.vat_tax_id  --Added for R12 retrofitment
            and lines.customer_trx_line_id = ctlgd.customer_trx_line_id
            and ctlgd.gl_date between i_dte_start_date and i_dte_end_date
            and ctlgd.gl_posted_date is not null
            and trx.complete_flag = 'Y'
            and ctlgd.gl_date >= nvl(
            p_chr_exclusion_date,
            ctlgd.gl_date
         )
            and ctlgd.code_combination_id = glcc.code_combination_id
            and ctlgd.set_of_books_id = glsb.ledger_id --glsb.set_of_books_id --Modified/Commented for R12 Upgrade
            and glcc.chart_of_accounts_id = glsb.chart_of_accounts_id
            and glcc.segment1 between nvl(
            p_chr_comp_from,
            '0000'
         ) and nvl(
            p_chr_comp_to,
            'ZZZZ'
         )
            and ctlgd.set_of_books_id = p_num_set_of_books
            and hca.party_id = hp.party_id
            and hps.party_id = hp.party_id
            and hps.party_site_id = hcas.party_site_id
            and hcsu.cust_acct_site_id = hcas.cust_acct_site_id
            and hps.location_id = hl.location_id
            and nvl(
            hl.country,
            '~'
         ) <> 'RO'
            and exists (
            select 1
              from fnd_lookup_values flv
             where flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
               and flv.language = userenv('lang')
               and flv.tag = 'EU_CTR'
               and nvl(
               flv.enabled_flag,
               'N'
            ) = 'Y'
               and sysdate between nvl(
               flv.start_date_active,
               sysdate
            ) and nvl(
               flv.end_date_active,
               sysdate
            )
               and nvl(
               hl.country,
               '~'
            ) = flv.description
         )
            and hca.cust_account_id = trx.bill_to_customer_id
            and hcsu.site_use_id = trx.bill_to_site_use_id
            and al_class.lookup_type = 'AUTOGL_TYPE'
            and al_class.lookup_code = ctlgd.account_class
            and ( ( al_class.meaning = 'Revenue' )
             or ( lines.line_type = 'TAX' ) )
          group by trx.bill_to_customer_id,
                   hp.party_name,
                   hp.tax_reference,
                   'L',
                   1,
                   trx.trx_number,
                   lines.line_type,
                   ar_tax.percentage_rate  --Added for R12 retrofitment
         having round(
            sum(nvl(
               decode(
                  ctlgd.account_class,
                  'REC',
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     -nvl(
                        ctlgd.acctd_amount,
                        0
                     ),
                     null
                  ),
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     null,
                     nvl(
                        ctlgd.acctd_amount,
                        0
                     )
                  )
               ),
               0
            ) - nvl(
               decode(
                  ctlgd.account_class,
                  'REC',
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     null,
                     nvl(
                        ctlgd.acctd_amount,
                        0
                     )
                  ),
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     -nvl(
                        ctlgd.acctd_amount,
                        0
                     ),
                     null
                  )
               ),
               0
            )),
            0
         ) <> 0
         union all
                     --------------------------
                     --AP Invoices
                     --------------------------
                     /* Commented the code for R12 Retofitment*/
                     /* Start
                     SELECT pov.vendor_id,
                            pov.vendor_name,
                            --pov.vat_registration_num , --commented as per CR (open/closed issue 4 in MD050)
                            --pov.num_1099 , --commented as per CR#925466
                            povs.vat_registration_num, */
                            /*DECODE (flv.description,
                                    'PURCHASE_TAXCODE', 'A',
                                    'PURCHASE_OFFSET_TAXCODE', 'C',
                                    'PAID_VAT_SYS_TAXCODE', 'AI',
                                    'PURCHASE_TAXCODE_NON_EU','A')  End */
                                    /* Start flv.tag operation_type,-- Added on 24-mar-2017 End */

                            --'A',
                            /* Start
                            1,
                            inv.invoice_num,
                            --COUNT (inv.invoice_num),   -- Added on 10-Jan-2017
                            invd.line_type_lookup_code,
                            ROUND (
                               SUM (
                                  NVL (ael.accounted_dr, 0)
                                  - NVL (ael.accounted_cr, 0)),
                               0),
                            AP_TAX.tax_rate
                       FROM ap_accounting_events aae,
                            ap_ae_headers aeh,
                            ap_ae_lines ael,
                            ap_invoices inv,
                            ap_invoice_distributions invd,
                            gl_code_combinations glcc,
                            gl_sets_of_books glsb,
                            po_vendors pov,
                            po_vendor_sites povs,
                            AP_TAX_CODES AP_TAX,
                            fnd_lookup_values flv
                      WHERE     aae.accounting_event_id = aeh.accounting_event_id
                            AND flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                            AND flv.language = USERENV ('lang')
                            AND NVL (flv.enabled_flag, 'N') = 'Y'
                            AND SYSDATE BETWEEN NVL (flv.start_date_active,
                                                     SYSDATE)
                                            AND NVL (flv.end_date_active,
                                                     SYSDATE)
                            AND flv.description IN
                                   ('PURCHASE_TAXCODE',
                                    'PURCHASE_OFFSET_TAXCODE',
                                    'PAID_VAT_SYS_TAXCODE','PURCHASE_TAXCODE_NON_EU')
                            AND AP_TAX.name = SUBSTR (flv.lookup_code, 5)
                            AND AP_TAX.TAX_ID = INVD.TAX_CODE_ID
                            AND aeh.ae_header_id = ael.ae_header_id
                            AND aeh.gl_transfer_flag = 'Y'
                            AND ael.source_table = 'AP_INVOICE_DISTRIBUTIONS'
                            AND inv.invoice_id = invd.invoice_id
                            AND ael.source_id = invd.invoice_distribution_id
                            AND invd.line_type_lookup_code IN ('ITEM', 'TAX')
                            AND aeh.set_of_books_id = glsb.set_of_books_id
                            AND aeh.set_of_books_id = p_num_set_of_books
                            AND aae.accounting_date BETWEEN i_dte_start_date
                                                        AND i_dte_end_date
                            AND aae.accounting_date >=
                                   NVL (p_chr_exclusion_date,
                                        aae.accounting_date)
                            AND ael.code_combination_id =
                                   glcc.code_combination_id
                            AND glcc.chart_of_accounts_id =
                                   glsb.chart_of_accounts_id
                            AND glcc.segment1 BETWEEN NVL (p_chr_comp_from,
                                                           '0000')
                                                  AND NVL (p_chr_comp_to, 'ZZZZ')
                            AND inv.vendor_id = pov.vendor_id
                            AND pov.vendor_id = povs.vendor_id
                            AND inv.vendor_site_id = povs.vendor_site_id
                            AND NVL (povs.country, '~') <> 'RO'
                            AND EXISTS (SELECT 1
                                          FROM fnd_lookup_values flv1
                                         WHERE flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                           AND flv1.language = USERENV ('lang')
                                           AND flv1.tag = 'EU_CTR'
                                           AND NVL (flv1.enabled_flag, 'N') = 'Y'
                                           AND SYSDATE BETWEEN NVL (flv1.start_date_active,SYSDATE)
                                           AND NVL (flv1.end_date_active,SYSDATE)
                                           AND NVL (povs.country, '~') = flv1.description )
                            AND POV.VENDOR_TYPE_LOOKUP_CODE <> 'EMPLOYEE'
                            AND NOT EXISTS
                                       (SELECT 1
                                          FROM po_vendors pov1
                                         WHERE pov1.vendor_id = pov.vendor_id
                                               AND pov1.vendor_type_lookup_code =
                                                      'Internal')
                            AND NOT EXISTS
                                       (SELECT 1
                                          FROM ap_lookup_codes alc1
                                         WHERE alc1.lookup_type = 'INVOICE TYPE'
                                               AND alc1.lookup_code =
                                                      inv.invoice_type_lookup_code
                                               AND alc1.displayed_field IN
                                                      ('Expense Report',
                                                       'Withholding Tax'))
                   GROUP BY pov.vendor_id,
                            pov.vendor_name,
                            --pov.vat_registration_num , --commented as per CR (open/closed issue 4 in MD050)
                            -- pov.num_1099 , --commented as per CR# 925466
                            povs.vat_registration_num, End */
                            /*DECODE (flv.description,
                                    'PURCHASE_TAXCODE', 'A',
                                    'PURCHASE_OFFSET_TAXCODE', 'C',
                                    'PAID_VAT_SYS_TAXCODE', 'AI',
                                    'PURCHASE_TAXCODE_NON_EU','A'), */
                                   /* Start  flv.tag, -- Added on 24-Mar-2017  End */
                            --'A',
                            /* Start 1,
                            inv.invoice_num,
                            invd.line_type_lookup_code,
                            AP_TAX.tax_rate
                     HAVING ROUND (
                               SUM (
                                  NVL (ael.accounted_dr, 0)
                                  - NVL (ael.accounted_cr, 0)),
                               0) <> 0 End of Change */
--
--Retrofitted the Code for AP Invoices per R12 Upgrade
--
         select vendor_id,
                vendor_name,
                vat_registration_num,
                operation_type,
                1,
                invoice_num,
                case
                   when line_type_lookup_code in ( 'ITEM',
                                                   'ACCRUAL' ) then
                      'ITEM'
                   when line_type_lookup_code like '%TAX%' then
                      'TAX'
                   else
                      null
                end line_type_lookup_code,
                round(
                   sum(amount),
                   0
                ) amount,
                tax_rate
           from (
            select ap_invoice_main.*,
                   flv.tag operation_type
              from (
               select aps.vendor_id,
                      aps.vendor_name,
                      ass.vat_registration_num,
                      ai.invoice_num,
                      ail.line_type_lookup_code,
                         --NVL(ail.base_amount,ail.amount) amount,
                      ( nvl(
                         ail.base_amount,
                         ail.amount
                      ) + nvl(
                         (
                            select sum(nvl(
                               ail1.base_amount,
                               ail1.amount
                            )) --Modified for IM2237159
                                                            --NVL(ail1.base_amount,ail1.amount)
                              from apps.ap_invoice_distributions ail1
                             where ail1.invoice_id = ai.invoice_id
                               and ail1.line_type_lookup_code = 'ERV'
                               and ail1.invoice_line_number = ap_lines.line_number
                         ),
                         0
                      ) ) amount,
                      ail.summary_tax_line_id,
                      ail.detail_tax_dist_id,
                      ail.charge_applicable_to_dist_id,
                      ail.invoice_distribution_id,
                      nvl(
                         case
                            when ail.line_type_lookup_code like '%TAX%' then
                               (
                                  select tax_rate
                                    from zx_rec_nrec_dist zid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = ail.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = ail.detail_tax_dist_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            when ail.line_type_lookup_code not like '%TAX%' then
                               (
                                  select tax_rate
                                    from zx_rec_nrec_dist zid,
                                         apps.ap_invoice_distributions aid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = aid.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = aid.detail_tax_dist_id
                                     and aid.charge_applicable_to_dist_id = ail.invoice_distribution_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            else
                               null
                         end,
                         (
                            select percentage_rate
                              from zx_rates_b
                             where tax_rate_code = ap_lines.tax_classification_code
                               and tax_class = 'INPUT'
                               and active_flag = 'Y'
                               and sysdate between effective_from and nvl(
                               effective_to,
                               sysdate
                            )
                               and rownum = 1
                         )
                      ) tax_rate,
                      nvl(
                         case
                            when ail.line_type_lookup_code like '%TAX%' then
                               (
                                  select tax_rate_code
                                    from zx_rec_nrec_dist zid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = ail.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = ail.detail_tax_dist_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            when ail.line_type_lookup_code not like '%TAX%' then
                               (
                                  select tax_rate_code
                                    from zx_rec_nrec_dist zid,
                                         apps.ap_invoice_distributions aid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = aid.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = aid.detail_tax_dist_id
                                     and aid.charge_applicable_to_dist_id = ail.invoice_distribution_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            else
                               null
                         end,
                         ap_lines.tax_classification_code
                      ) tax_rate_code
                 from apps.ap_invoices ai,
                      apps.ap_invoice_lines ap_lines,
                      apps.ap_suppliers aps,
                      apps.ap_supplier_sites ass,
                      apps.ap_invoice_distributions ail,
                        -- XLA.XLA_TRANSACTION_ENTITIES XTE, --Commented as per RFC WF0030117
                      xla_transaction_entities xte, --Added as per RFC WF0030117
                         --XLA.XLA_EVENTS aae, --Commented as per RFC WF0030117
                      xla_events aae, --Added as per RFC WF0030117
                         --XLA.XLA_AE_HEADERS aeh, --Commented as per RFC WF0030117
                      xla_ae_headers aeh, --Added as per RFC WF0030117
                      gl_code_combinations glcc
                where ai.invoice_id = ail.invoice_id
                    -- AND ai.invoice_amount <> 0
                    -- AND ai.invoice_num IN ('587375','587382','587379')
                  and ai.vendor_site_id = ass.vendor_site_id (+)
                  and aps.vendor_id = ass.vendor_id
                  and ai.vendor_id = aps.vendor_id
                  and ai.vendor_id = ass.vendor_id
                  and ( ail.line_type_lookup_code in ( 'ITEM',
                                                       'ACCRUAL' )
                   or ( ail.line_type_lookup_code like '%TAX%' ) )
                  and ap_lines.invoice_id = ai.invoice_id
                  and ap_lines.invoice_id = ail.invoice_id
                  and ap_lines.line_number = ail.invoice_line_number
                  and ai.org_id = ap_lines.org_id
                  and ap_lines.org_id = ail.org_id
                  and xte.application_id = 200
                  and aeh.application_id = 200
                  and aae.application_id = 200
                  and xte.entity_code = 'AP_INVOICES'
                  and xte.ledger_id = ai.set_of_books_id
                  and nvl(
                  xte.source_id_int_1,
                  -99
               ) = ai.invoice_id
                  and aae.entity_id = xte.entity_id
                  and aae.event_id = aeh.event_id
                  and aae.event_type_code in ( 'INVOICE VALIDATED',
                                               'CREDIT MEMO VALIDATED' )
                  and aeh.gl_transfer_status_code = 'Y'
                  and ail.accounting_date between i_dte_start_date and i_dte_end_date
                  and ail.accounting_date >= nvl(
                  p_chr_exclusion_date,
                  ail.accounting_date
               )
                  and nvl(
                  ass.country,
                  '~'
               ) <> 'RO'
                  and exists (
                  select 1
                    from fnd_lookup_values flv1
                   where flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
                     and flv1.language = userenv('lang')
                     and flv1.tag = 'EU_CTR'
                     and nvl(
                     flv1.enabled_flag,
                     'N'
                  ) = 'Y'
                     and sysdate between nvl(
                     flv1.start_date_active,
                     sysdate
                  ) and nvl(
                     flv1.end_date_active,
                     sysdate
                  )
                     and nvl(
                     ass.country,
                     '~'
                  ) = flv1.description
               )
                  and upper(aps.vendor_type_lookup_code) not in ( 'EMPLOYEE',
                                                                  'INTERNAL' )
                  and glcc.code_combination_id = ail.dist_code_combination_id
                  and glcc.segment1 between nvl(
                  p_chr_comp_from,
                  '0000'
               ) and nvl(
                  p_chr_comp_to,
                  'ZZZZ'
               )
                  and not exists (
                  select 1
                    from apps.ap_lookup_codes alc1
                   where alc1.lookup_type = 'INVOICE TYPE'
                     and alc1.lookup_code = ai.invoice_type_lookup_code
                     and alc1.displayed_field in ( 'Expense Report',
                                                   'Withholding Tax' )
               )
            ) ap_invoice_main,
                   fnd_lookup_values flv
             where flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
               and flv.language = userenv('lang')
               and nvl(
               flv.enabled_flag,
               'N'
            ) = 'Y'
               and sysdate between nvl(
               flv.start_date_active,
               sysdate
            ) and nvl(
               flv.end_date_active,
               sysdate
            )
               and flv.description in ( 'PURCHASE_TAXCODE',
                                        'PURCHASE_OFFSET_TAXCODE',
                                        'PAID_VAT_SYS_TAXCODE',
                                        'PURCHASE_TAXCODE_NON_EU' )
               and ap_invoice_main.tax_rate_code = substr(
               flv.lookup_code,
               5
            )
         ) ap_invoices
          group by vendor_id,
                   vendor_name,
                   vat_registration_num,
                   operation_type,
                   1,
                   invoice_num,
                   line_type_lookup_code,
                   tax_rate
      )
       group by operator_id_dummy,
                operator_name,
                vat_reg_num,
                operation_type,
                ar_join_col,
                  -- count_inv,
                tax_rate
      having sum(decode(
         line_type,
         'ITEM',
         0,
         'LINE',
         0,
         'TAX',
         tax_base
      )) <> 0
       order by tax_rate desc,
                operator_name asc;

      cursor cur_ar_ap_non_eu (
         p_num_set_of_books   number,
         p_chr_exclusion_date date,
         i_dte_start_date     date,
         i_dte_end_date       date,
         p_chr_comp_from      varchar2,
         p_chr_comp_to        varchar
      ) is
      select operator_id_dummy,
             operator_name,
             vat_reg_num,
             operation_type,
             ar_join_col,
             count(distinct inv_num) count_inv,
                  --count_inv,
                  --LINE_TYPE ,
             sum(decode(
                line_type,
                'ITEM',
                tax_base,
                'LINE',
                tax_base,
                'TAX',
                0
             )) line_total,
             sum(decode(
                line_type,
                'ITEM',
                0,
                'LINE',
                0,
                'TAX',
                tax_base
             )) tax_total,
             tax_rate
        from (  -------------------------------------------------------------
                     --AR Invoices
                     -------------------------------------------------------------
         select trx.bill_to_customer_id operator_id_dummy,
                hp.party_name operator_name,
                hp.tax_reference vat_reg_num,
                'L ' operation_type,
                1 ar_join_col,
                trx.trx_number inv_num,
                            --COUNT (DISTINCT trx.trx_number) count_inv, -- Added on 10-Jan-2017
                lines.line_type,
                round(
                   sum(nvl(
                      decode(
                         ctlgd.account_class,
                         'REC',
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            -nvl(
                               ctlgd.acctd_amount,
                               0
                            ),
                            null
                         ),
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            null,
                            nvl(
                               ctlgd.acctd_amount,
                               0
                            )
                         )
                      ),
                      0
                   ) - nvl(
                      decode(
                         ctlgd.account_class,
                         'REC',
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            null,
                            nvl(
                               ctlgd.acctd_amount,
                               0
                            )
                         ),
                         decode(
                            sign(nvl(
                               ctlgd.amount,
                               0
                            )),
                            -1,
                            -nvl(
                               ctlgd.acctd_amount,
                               0
                            ),
                            null
                         )
                      ),
                      0
                   )),
                   0
                ) tax_base,
                ar_tax.percentage_rate tax_rate  --Added for R12 retrofitment
           from ra_cust_trx_line_gl_dist ctlgd,
                ra_customer_trx trx,
                ra_customer_trx_lines lines,
                gl_code_combinations glcc,
                            --gl_sets_of_books glsb, --Commented for R12 Upgrade
                apps.gl_ledgers glsb,  --Added for R12 Upgrade
                hz_parties hp,
                hz_party_sites hps,
                hz_cust_accounts hca,
                hz_cust_acct_sites hcas,
                hz_cust_site_uses hcsu,
                hz_locations hl,
                ar_lookups al_class,
                zx_rates_b ar_tax  --Added for R12 retrofitment
          where trx.customer_trx_id = lines.customer_trx_id
            and trx.customer_trx_id = ctlgd.customer_trx_id
                            --AND AR_TAX.VAT_TAX_ID = LINES.VAT_TAX_ID
            and ar_tax.tax_rate_id = lines.vat_tax_id  --Added for R12 retrofitment
            and lines.customer_trx_line_id = ctlgd.customer_trx_line_id
            and ctlgd.gl_date between i_dte_start_date and i_dte_end_date
            and ctlgd.gl_posted_date is not null
            and trx.complete_flag = 'Y'
            and ctlgd.gl_date >= nvl(
            p_chr_exclusion_date,
            ctlgd.gl_date
         )
            and ctlgd.code_combination_id = glcc.code_combination_id
            and ctlgd.set_of_books_id = glsb.ledger_id --glsb.set_of_books_id --Modified/Commented for R12 Upgrade
            and glcc.chart_of_accounts_id = glsb.chart_of_accounts_id
            and glcc.segment1 between nvl(
            p_chr_comp_from,
            '0000'
         ) and nvl(
            p_chr_comp_to,
            'ZZZZ'
         )
            and ctlgd.set_of_books_id = p_num_set_of_books
            and hca.party_id = hp.party_id
            and hps.party_id = hp.party_id
            and hps.party_site_id = hcas.party_site_id
            and hcsu.cust_acct_site_id = hcas.cust_acct_site_id
            and hps.location_id = hl.location_id
            and nvl(
            hl.country,
            '~'
         ) <> 'RO'
            and not exists (
            select 1
              from fnd_lookup_values flv1
             where flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
               and flv1.language = userenv('lang')
               and flv1.tag = 'EU_CTR'
               and nvl(
               flv1.enabled_flag,
               'N'
            ) = 'Y'
               and sysdate between nvl(
               flv1.start_date_active,
               sysdate
            ) and nvl(
               flv1.end_date_active,
               sysdate
            )
               and nvl(
               hl.country,
               '~'
            ) = flv1.description
         )
            and hca.cust_account_id = trx.bill_to_customer_id
            and hcsu.site_use_id = trx.bill_to_site_use_id
            and al_class.lookup_type = 'AUTOGL_TYPE'
            and al_class.lookup_code = ctlgd.account_class
            and ( ( al_class.meaning = 'Revenue' )
             or ( lines.line_type = 'TAX' ) )
          group by trx.bill_to_customer_id,
                   hp.party_name,
                   hp.tax_reference,
                   'L',
                   1,
                   trx.trx_number,
                   lines.line_type,
                   ar_tax.percentage_rate  --Added for R12 retrofitment
         having round(
            sum(nvl(
               decode(
                  ctlgd.account_class,
                  'REC',
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     -nvl(
                        ctlgd.acctd_amount,
                        0
                     ),
                     null
                  ),
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     null,
                     nvl(
                        ctlgd.acctd_amount,
                        0
                     )
                  )
               ),
               0
            ) - nvl(
               decode(
                  ctlgd.account_class,
                  'REC',
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     null,
                     nvl(
                        ctlgd.acctd_amount,
                        0
                     )
                  ),
                  decode(
                     sign(nvl(
                        ctlgd.amount,
                        0
                     )),
                     -1,
                     -nvl(
                        ctlgd.acctd_amount,
                        0
                     ),
                     null
                  )
               ),
               0
            )),
            0
         ) <> 0
         union all
                     --------------------------
                     --AP Invoices
                     --------------------------
                     /* Commented the code for R12 Retofitment*/
                     /* Start
                     SELECT pov.vendor_id,
                            pov.vendor_name,
                            --pov.vat_registration_num , --commented as per CR (open/closed issue 4 in MD050)
                            --pov.num_1099 , --commented as per CR#925466
                            povs.vat_registration_num,
                            --DECODE (flv.description,
                              --      'PURCHASE_TAXCODE', 'A',
                              --      'PURCHASE_OFFSET_TAXCODE', 'C',
                              --      'PAID_VAT_SYS_TAXCODE', 'AI',
                              --      'PURCHASE_TAXCODE_NON_EU','A')
                                    flv.tag -- Added on 24-Mar-2017
                               operation_type,
                            --'A',
                            1,
                            inv.invoice_num,
                            --COUNT (inv.invoice_num),   -- Added on 10-Jan-2017
                            invd.line_type_lookup_code,
                            ROUND (
                               SUM (
                                  NVL (ael.accounted_dr, 0)
                                  - NVL (ael.accounted_cr, 0)),
                               0),
                            AP_TAX.tax_rate
                       FROM ap_accounting_events aae,
                            ap_ae_headers aeh,
                            ap_ae_lines ael,
                            ap_invoices inv,
                            ap_invoice_distributions invd,
                            gl_code_combinations glcc,
                            gl_sets_of_books glsb,
                            po_vendors pov,
                            po_vendor_sites povs,
                            AP_TAX_CODES AP_TAX,
                            fnd_lookup_values flv
                      WHERE     aae.accounting_event_id = aeh.accounting_event_id
                            AND flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                            AND flv.language = USERENV ('lang')
                            AND NVL (flv.enabled_flag, 'N') = 'Y'
                            AND SYSDATE BETWEEN NVL (flv.start_date_active,
                                                     SYSDATE)
                                            AND NVL (flv.end_date_active,
                                                     SYSDATE)
                            AND flv.description IN
                                   ('PURCHASE_TAXCODE',
                                    'PURCHASE_OFFSET_TAXCODE',
                                    'PAID_VAT_SYS_TAXCODE','PURCHASE_TAXCODE_NON_EU')
                            AND AP_TAX.name = SUBSTR (flv.lookup_code, 5)
                            AND AP_TAX.TAX_ID = INVD.TAX_CODE_ID
                            AND aeh.ae_header_id = ael.ae_header_id
                            AND aeh.gl_transfer_flag = 'Y'
                            AND ael.source_table = 'AP_INVOICE_DISTRIBUTIONS'
                            AND inv.invoice_id = invd.invoice_id
                            AND ael.source_id = invd.invoice_distribution_id
                            AND invd.line_type_lookup_code IN ('ITEM', 'TAX')
                            AND aeh.set_of_books_id = glsb.set_of_books_id
                            AND aeh.set_of_books_id = p_num_set_of_books
                            AND aae.accounting_date BETWEEN i_dte_start_date
                                                        AND i_dte_end_date
                            AND aae.accounting_date >=
                                   NVL (p_chr_exclusion_date,
                                        aae.accounting_date)
                            AND ael.code_combination_id =
                                   glcc.code_combination_id
                            AND glcc.chart_of_accounts_id =
                                   glsb.chart_of_accounts_id
                            AND glcc.segment1 BETWEEN NVL (p_chr_comp_from,
                                                           '0000')
                                                  AND NVL (p_chr_comp_to, 'ZZZZ')
                            AND inv.vendor_id = pov.vendor_id
                            AND pov.vendor_id = povs.vendor_id
                            AND inv.vendor_site_id = povs.vendor_site_id
                            AND NVL (povs.country, '~') <> 'RO'
                            AND not Exists (
                            select 1 from fnd_lookup_values flv1
                            where flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
                            AND flv1.language = USERENV ('lang')
                            AND flv1.tag = 'EU_CTR'
                            AND NVL (flv1.enabled_flag, 'N') = 'Y'
                            AND SYSDATE BETWEEN NVL (flv1.start_date_active,
                                                     SYSDATE)
                                            AND NVL (flv1.end_date_active,
                                                     SYSDATE)
                            AND NVL (povs.country, '~') = flv1.description )
                            AND POV.VENDOR_TYPE_LOOKUP_CODE <> 'EMPLOYEE'
                            AND NOT EXISTS
                                       (SELECT 1
                                          FROM po_vendors pov1
                                         WHERE pov1.vendor_id = pov.vendor_id
                                               AND pov1.vendor_type_lookup_code =
                                                      'Internal')
                            AND NOT EXISTS
                                       (SELECT 1
                                          FROM ap_lookup_codes alc1
                                         WHERE alc1.lookup_type = 'INVOICE TYPE'
                                               AND alc1.lookup_code =
                                                      inv.invoice_type_lookup_code
                                               AND alc1.displayed_field IN
                                                      ('Expense Report',
                                                       'Withholding Tax'))
                   GROUP BY pov.vendor_id,
                            pov.vendor_name,
                            --pov.vat_registration_num , --commented as per CR (open/closed issue 4 in MD050)
                            -- pov.num_1099 , --commented as per CR# 925466
                            povs.vat_registration_num,
                            -- DECODE (flv.description,
                            --        'PURCHASE_TAXCODE', 'A',
                            --        'PURCHASE_OFFSET_TAXCODE', 'C',
                            --        'PAID_VAT_SYS_TAXCODE', 'AI','PURCHASE_TAXCODE_NON_EU','A'),
                                    flv.tag, -- Added on 24-Mar-2017
                            --'A',
                            1,
                            inv.invoice_num,
                            invd.line_type_lookup_code,
                            AP_TAX.tax_rate
                     HAVING ROUND (
                               SUM (
                                  NVL (ael.accounted_dr, 0)
                                  - NVL (ael.accounted_cr, 0)),
                               0) <> 0
                              End  */
--
--Retrofitted the Code for AP Invoices per R12 Upgrade
--
         select vendor_id,
                vendor_name,
                vat_registration_num,
                operation_type,
                1,
                invoice_num,
                case
                   when line_type_lookup_code in ( 'ITEM',
                                                   'ACCRUAL' ) then
                      'ITEM'
                   when line_type_lookup_code like '%TAX%' then
                      'TAX'
                   else
                      null
                end line_type_lookup_code,
                round(
                   sum(amount),
                   0
                ) amount,
                tax_rate
           from (
            select ap_invoice_main.*,
                   flv.tag operation_type
              from (
               select aps.vendor_id,
                      aps.vendor_name,
                      ass.vat_registration_num,
                      ai.invoice_num,
                      ail.line_type_lookup_code,
                         --NVL(ail.base_amount,ail.amount) amount,
                      ( nvl(
                         ail.base_amount,
                         ail.amount
                      ) + nvl(
                         (
                            select sum(nvl(
                               ail1.base_amount,
                               ail1.amount
                            )) --Modified for IM2237159
                                                                    --NVL(ail1.base_amount,ail1.amount)
                              from apps.ap_invoice_distributions ail1
                             where ail1.invoice_id = ai.invoice_id
                               and ail1.line_type_lookup_code = 'ERV'
                               and ail1.invoice_line_number = ap_lines.line_number
                         ),
                         0
                      ) ) amount,
                      ail.summary_tax_line_id,
                      ail.detail_tax_dist_id,
                      ail.charge_applicable_to_dist_id,
                      ail.invoice_distribution_id,
                      nvl(
                         case
                            when ail.line_type_lookup_code like '%TAX%' then
                               (
                                  select tax_rate
                                    from zx_rec_nrec_dist zid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = ail.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = ail.detail_tax_dist_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            when ail.line_type_lookup_code not like '%TAX%' then
                               (
                                  select tax_rate
                                    from zx_rec_nrec_dist zid,
                                         apps.ap_invoice_distributions aid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = aid.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = aid.detail_tax_dist_id
                                     and aid.charge_applicable_to_dist_id = ail.invoice_distribution_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            else
                               null
                         end,
                         (
                            select percentage_rate
                              from zx_rates_b
                             where tax_rate_code = ap_lines.tax_classification_code
                               and tax_class = 'INPUT'
                               and active_flag = 'Y'
                               and sysdate between effective_from and nvl(
                               effective_to,
                               sysdate
                            )
                               and rownum = 1
                         )
                      ) tax_rate,
                      nvl(
                         case
                            when ail.line_type_lookup_code like '%TAX%' then
                               (
                                  select tax_rate_code
                                    from zx_rec_nrec_dist zid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = ail.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = ail.detail_tax_dist_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            when ail.line_type_lookup_code not like '%TAX%' then
                               (
                                  select tax_rate_code
                                    from zx_rec_nrec_dist zid,
                                         apps.ap_invoice_distributions aid,
                                         fnd_lookup_values flv
                                   where zid.application_id = 200
                                     and zid.entity_code = 'AP_INVOICES'
                                     and zid.event_class_code in('STANDARD INVOICES',
                                                                 'PREPAYMENT INVOICES',
                                                                 'EXPENSE REPORTS')
                                     and zid.trx_id = ai.invoice_id
                                     and zid.summary_tax_line_id = aid.summary_tax_line_id
                                     and zid.rec_nrec_tax_dist_id = aid.detail_tax_dist_id
                                     and aid.charge_applicable_to_dist_id = ail.invoice_distribution_id
                                     and flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
                                     and flv.language = userenv('lang')
                                     and nvl(
                                     flv.enabled_flag,
                                     'N'
                                  ) = 'Y'
                                     and sysdate between nvl(
                                     flv.start_date_active,
                                     sysdate
                                  ) and nvl(
                                     flv.end_date_active,
                                     sysdate
                                  )
                                     and flv.description in('PURCHASE_TAXCODE',
                                                            'PURCHASE_OFFSET_TAXCODE',
                                                            'PAID_VAT_SYS_TAXCODE',
                                                            'PURCHASE_TAXCODE_NON_EU')
                                     and zid.tax_rate_code = substr(
                                     flv.lookup_code,
                                     5
                                  )
                                     and rownum = 1
                               )
                            else
                               null
                         end,
                         ap_lines.tax_classification_code
                      ) tax_rate_code
                 from apps.ap_invoices ai,
                      apps.ap_invoice_lines ap_lines,
                      apps.ap_suppliers aps,
                      apps.ap_supplier_sites ass,
                      apps.ap_invoice_distributions ail,
                         --XLA.XLA_TRANSACTION_ENTITIES XTE, --Commented as per RFC WF0030117
                      xla_transaction_entities xte, --Added as per RFC WF0030117
                         --XLA.XLA_EVENTS aae, --Commented as per RFC WF0030117
                      xla_events aae, --Added as per RFC WF0030117
                         --XLA.XLA_AE_HEADERS aeh, --Commented as per RFC WF0030117
                      xla_ae_headers aeh, --Added as per RFC WF0030117
                      gl_code_combinations glcc
                where ai.invoice_id = ail.invoice_id
                    -- AND ai.invoice_amount <> 0
                    -- AND ai.invoice_num IN ('587375','587382','587379')
                  and ai.vendor_site_id = ass.vendor_site_id (+)
                  and aps.vendor_id = ass.vendor_id
                  and ai.vendor_id = aps.vendor_id
                  and ai.vendor_id = ass.vendor_id
                  and ( ail.line_type_lookup_code in ( 'ITEM',
                                                       'ACCRUAL' )
                   or ( ail.line_type_lookup_code like '%TAX%' ) )
                  and ap_lines.invoice_id = ai.invoice_id
                  and ap_lines.invoice_id = ail.invoice_id
                  and ap_lines.line_number = ail.invoice_line_number
                  and ai.org_id = ap_lines.org_id
                  and ap_lines.org_id = ail.org_id
                  and xte.application_id = 200
                  and aeh.application_id = 200
                  and aae.application_id = 200
                  and xte.entity_code = 'AP_INVOICES'
                  and xte.ledger_id = ai.set_of_books_id
                  and nvl(
                  xte.source_id_int_1,
                  -99
               ) = ai.invoice_id
                  and aae.entity_id = xte.entity_id
                  and aae.event_id = aeh.event_id
                  and aae.event_type_code in ( 'INVOICE VALIDATED',
                                               'CREDIT MEMO VALIDATED' )
                  and aeh.gl_transfer_status_code = 'Y'
                  and ail.accounting_date between i_dte_start_date and i_dte_end_date
                  and ail.accounting_date >= nvl(
                  p_chr_exclusion_date,
                  ail.accounting_date
               )
                  and nvl(
                  ass.country,
                  '~'
               ) <> 'RO'
                  and not exists (
                  select 1
                    from fnd_lookup_values flv1
                   where flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
                     and flv1.language = userenv('lang')
                     and flv1.tag = 'EU_CTR'
                     and nvl(
                     flv1.enabled_flag,
                     'N'
                  ) = 'Y'
                     and sysdate between nvl(
                     flv1.start_date_active,
                     sysdate
                  ) and nvl(
                     flv1.end_date_active,
                     sysdate
                  )
                     and nvl(
                     ass.country,
                     '~'
                  ) = flv1.description
               )
                  and upper(aps.vendor_type_lookup_code) not in ( 'EMPLOYEE',
                                                                  'INTERNAL' )
                  and glcc.code_combination_id = ail.dist_code_combination_id
                  and glcc.segment1 between nvl(
                  p_chr_comp_from,
                  '0000'
               ) and nvl(
                  p_chr_comp_to,
                  'ZZZZ'
               )
                  and not exists (
                  select 1
                    from apps.ap_lookup_codes alc1
                   where alc1.lookup_type = 'INVOICE TYPE'
                     and alc1.lookup_code = ai.invoice_type_lookup_code
                     and alc1.displayed_field in ( 'Expense Report',
                                                   'Withholding Tax' )
               )
            ) ap_invoice_main,
                   fnd_lookup_values flv
             where flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
               and flv.language = userenv('lang')
               and nvl(
               flv.enabled_flag,
               'N'
            ) = 'Y'
               and sysdate between nvl(
               flv.start_date_active,
               sysdate
            ) and nvl(
               flv.end_date_active,
               sysdate
            )
               and flv.description in ( 'PURCHASE_TAXCODE',
                                        'PURCHASE_OFFSET_TAXCODE',
                                        'PAID_VAT_SYS_TAXCODE',
                                        'PURCHASE_TAXCODE_NON_EU' )
               and ap_invoice_main.tax_rate_code = substr(
               flv.lookup_code,
               5
            )
         ) ap_invoices
          group by vendor_id,
                   vendor_name,
                   vat_registration_num,
                   operation_type,
                   1,
                   invoice_num,
                   line_type_lookup_code,
                   tax_rate
      )
       group by operator_id_dummy,
                operator_name,
                vat_reg_num,
                operation_type,
                ar_join_col,
                  -- count_inv,
                tax_rate
      having sum(decode(
         line_type,
         'ITEM',
         0,
         'LINE',
         0,
         'TAX',
         tax_base
      )) <> 0
       order by tax_rate desc,
                operator_name asc;
   begin
      -- setting org context to Operating unit id
      -- fnd_client_info.set_org_context (v_num_org_id); -- Added on 11-Jan-2017 rfc # 14122 -- Commented.

      mo_global.set_policy_context(
         'S',
         v_num_org_id
      );  --Added as part of R12 Retrofit
      fnd_file.put_line(
         fnd_file.log,
         'ORG Set to : ' || v_num_org_id
      );
      fnd_file.put_line(
         fnd_file.log,
         'v_num_org_id : '
         || v_num_org_id
         || chr(13)
         || 'v_num_set_of_books : '
         || v_num_set_of_books
         || chr(13)
         || 'i_chr_year : '
         || i_chr_year
         || chr(13)
         || 'i_chr_period_name : '
         || i_chr_period_name
      );

      if i_chr_period_name = '01' then
         v_chr_start_dd_mon := '01-APR';
         v_chr_end_dd_mon := '30-APR';
      elsif i_chr_period_name = '02' then
         v_chr_start_dd_mon := '01-MAY';
         v_chr_end_dd_mon := '31-MAY';
      elsif i_chr_period_name = '03' then
         v_chr_start_dd_mon := '01-JUN';
         v_chr_end_dd_mon := '30-JUN';
      elsif i_chr_period_name = '04' then
         v_chr_start_dd_mon := '01-JUL';
         v_chr_end_dd_mon := '31-JUL';
      elsif i_chr_period_name = '05' then
         v_chr_start_dd_mon := '01-AUG';
         v_chr_end_dd_mon := '31-AUG';
      elsif i_chr_period_name = '06' then
         v_chr_start_dd_mon := '01-SEP';
         v_chr_end_dd_mon := '30-SEP';
      elsif i_chr_period_name = '07' then
         v_chr_start_dd_mon := '01-OCT';
         v_chr_end_dd_mon := '31-OCT';
      elsif i_chr_period_name = '08' then
         v_chr_start_dd_mon := '01-NOV';
         v_chr_end_dd_mon := '30-NOV';
      elsif i_chr_period_name = '09' then
         v_chr_start_dd_mon := '01-DEC';
         v_chr_end_dd_mon := '31-DEC';
      elsif i_chr_period_name = '10' then
         v_chr_start_dd_mon := '01-JAN';
         v_chr_end_dd_mon := '31-JAN';
      elsif i_chr_period_name = '12' then
         v_chr_start_dd_mon := '01-MAR';
         v_chr_end_dd_mon := '31-MAR';
      end if;

      if i_chr_period_name = '11' then
         if (
            mod(
               i_chr_year,
               4
            ) = 0
            and mod(
               i_chr_year,
               100
            ) != 0
         )
         or ( mod(
            i_chr_year,
            400
         ) = 0 ) then
            v_chr_start_dd_mon := '01-FEB';
            v_chr_end_dd_mon := '29-FEB';
         else
            v_chr_start_dd_mon := '01-FEB';
            v_chr_end_dd_mon := '28-FEB';
         end if;
      end if;

      v_dte_start_date := to_date ( v_chr_start_dd_mon
                                    || '-'
                                    || i_chr_year
                                    || ' 00:00:00','DD-MON-YYYY hh24:mi:ss' );
      v_dte_end_date := to_date ( v_chr_end_dd_mon
                                  || '-'
                                  || i_chr_year
                                  || ' 23:59:59','DD-MON-YYYY hh24:mi:ss' );

      select decode(
         i_chr_period_name,
         '10',
         '01',
         '11',
         '02',
         '12',
         '03',
         '01',
         '04',
         '02',
         '05',
         '03',
         '06',
         '04',
         '07',
         '05',
         '08',
         '06',
         '09',
         '07',
         '10',
         '08',
         '11',
         '09',
         '12'
      )
        into v_chr_month
        from dual;

      begin
         select description
           into v_chr_d394_type
           from fnd_lookup_values
          where lookup_type = 'EMR PURCHASES VAL RO JFI'
            and lookup_code = 'D394_PERIOD'
            and nvl(
            enabled_flag,
            'N'
         ) = 'Y'
            and sysdate between nvl(
            start_date_active,
            sysdate
         ) and nvl(
            end_date_active,
            sysdate
         )
            and language = userenv('lang')
            and rownum = 1;
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               'Exception while finding the Period Type in Lookup : ' || sqlerrm
            );
      end;

      fnd_file.put_line(
         fnd_file.log,
         'v_dte_start_date : ' || v_dte_start_date
      );
      fnd_file.put_line(
         fnd_file.log,
         'v_dte_end_date : ' || v_dte_end_date
      );
      fnd_file.put_line(
         fnd_file.output,
         '<?xml version="1.0" encoding="UTF-8"?>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '<form1>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '<body1>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '<sub_per>'
         || chr(13)
         || '<an_r>'
         || i_chr_year
         || '</an_r>'
         || chr(13)
         || '<luna_r>'
         || v_chr_month
         || '</luna_r>'
         || chr(13)
         || '<TIP_D394>'
         || v_chr_d394_type
         || '</TIP_D394>'
         || '</sub_per>'
      );

      --fnd_file.put_line (fnd_file.LOG, 'Came to 1');

      begin
         select description
           into v_chr_email
           from fnd_lookup_values
          where lookup_type = 'EMR PURCHASES VAL RO JFI'
            and language = userenv('lang')
            and lookup_code = 'EMAIL_ADDRESS_RO'
            and nvl(
            enabled_flag,
            'N'
         ) = 'Y'
            and sysdate between nvl(
            start_date_active,
            sysdate
         ) and nvl(
            end_date_active,
            sysdate
         )
            and rownum = 1;
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               'Exception while finding the v_chr_email in Lookup : ' || sqlerrm
            );
      end;

      --fnd_file.put_line (fnd_file.LOG, 'Came to 2');

      begin
         select hl.address_line_1,
                hl.town_or_city
                || ', '
                || address_line_2
                || ', cod poştal '
                || postal_code,
                hl.telephone_number_1,
                hl.telephone_number_2
           into
            v_chr_tax_payer_name,
            v_chr_tax_payer_add,
            v_chr_tax_payer_tel,
            v_chr_tax_payer_fax
           from hr_organization_units hou,
                hr_locations hl
          where hou.location_id = hl.location_id
            and hou.organization_id = v_num_org_id
            and rownum = 1;
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               'Exception while fetching Tax payer details : ' || sqlerrm
            );
      end;

      --fnd_file.put_line (fnd_file.LOG, 'Came to 3');

      begin
         select replace(
            replace(
               replace(
                  replace(
                     vat_registration_num,
                     'RO',
                     ''
                  ),
                  'ro',
                  ''
               ),
               'Ro',
               ''
            ),
            'rO',
            ''
         )
           into v_emr_vat_num
           from financials_system_parameters
          where rownum = 1;
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               'Exception while fetching vat_registration_num : ' || sqlerrm
            );
      end;

      --fnd_file.put_line (fnd_file.LOG, 'Came to 4');
      fnd_file.put_line(
         fnd_file.output,
         '<sub_dateDeIdentificare>'
         || chr(13)
         || '<cif>'
         || v_emr_vat_num
         || '</cif>'
         || chr(13)
         || '<den>'
         || xxgl_convert_chars(v_chr_tax_payer_name)
         || '</den>'
         || chr(13)
         || '<adresa>'
         || xxgl_convert_chars(v_chr_tax_payer_add)
         || '</adresa>'
         || chr(13)
         || '<telefon>'
         || v_chr_tax_payer_tel
         || '</telefon>'
         || chr(13)
         || '<fax>'
         || v_chr_tax_payer_fax
         || '</fax>'
         || chr(13)
         || '<mail>'
         || v_chr_email
         || '</mail>'
         || chr(13)
         || '</sub_dateDeIdentificare>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '</body1>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '<rezI><i2>'
      );

      --fnd_file.put_line (fnd_file.LOG, 'Came to 5');

      -- Data retrieva for section 2.1
      begin
         begin
            select description
              into v_chr_trx_ser_code
              from fnd_lookup_values flv
             where flv.lookup_type = 'EMR PURCHASES VAL RO JFI'
               and flv.language = userenv('lang')
               and flv.meaning = 'TRX_SERIAL_CODE'
               and nvl(
               flv.enabled_flag,
               'N'
            ) = 'Y'
               and sysdate between nvl(
               flv.start_date_active,
               sysdate
            ) and nvl(
               flv.end_date_active,
               sysdate
            );
         exception
            when others then
               v_chr_trx_ser_code := 'EPM';
               fnd_file.put_line(
                  fnd_file.log,
                  'Exception while fetching TRX SERIAL CODE for section 2.1 : ' || sqlerrm
               );
         end;

         --fnd_file.put_line (fnd_file.LOG, 'Came to 6');

        /* BEGIN
            SELECT CASE
                      WHEN TO_NUMBER (i_chr_period_name) IN (7, 8, 9)
                      THEN
                         i_chr_year
                      ELSE
                         TO_CHAR (TO_NUMBER (i_chr_year) - 1)
                   END
              INTO v_chr_year
              FROM DUAL;*/
         v_chr_year := i_chr_year;
            /*fnd_file.put_line (
               fnd_file.LOG,
               'Year Selected for Start of INV Range : ' || v_chr_year);
         EXCEPTION
            WHEN OTHERS
            THEN
               fnd_file.put_line (
                  fnd_file.LOG,
                  'Exception while fetching year for section 2.1 : '
                  || SQLERRM);
         END; */

         --fnd_file.put_line (fnd_file.LOG, 'Came to 7');

         for rec_cur_ar_yr_det in cur_ar_yr_det(v_chr_year) loop
            fnd_file.put_line(
               fnd_file.log,
               'Inside cur_ar_yr_det'
            );
            fnd_file.put_line(
               fnd_file.output,
               '<plaja1>'
               || '<serie_i>'
               || v_chr_trx_ser_code
               || '</serie_i>'
               || '<nr_i>'
               || rec_cur_ar_yr_det.trx_number
               || '</nr_i><serie_f /><nr_f />'
               || '</plaja1>'
            );
         end loop;
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               'Exception while fetching section 2.1 : ' || sqlerrm
            );
      end;

      fnd_file.put_line(
         fnd_file.output,
         ' <facturi2>'
      );

      -- Data retrieval for Section 2.2 in D394
      begin
         for rec_cur_ar_month_det in cur_ar_month_det(
            v_dte_start_date,
            v_dte_end_date
         ) loop

            --fnd_file.put_line (fnd_file.LOG, 'Inside cur_ar_month_det');
            v_num_var := xxgl_pursaleswro_ro_pkg.xxgl_split_items_func(
               rec_cur_ar_month_det.data,
               ','
            );
            v_num_start := v_num_var(1);
            for temp in 1..v_num_var.count loop
               v_num_end := v_num_var(temp);

               --fnd_file.put_line (fnd_file.LOG, 'Inside cur_ar_month_det 1');

               if ( temp < v_num_var.count ) then
                  if v_num_end + 1 = v_num_var(temp + 1) then
                     v_num_end := v_num_var(temp + 1);

                     --fnd_file.put_line (fnd_file.LOG, 'Inside cur_ar_month_det 2');
                  else

                     --fnd_file.put_line (fnd_file.LOG, 'Inside cur_ar_month_det 3');

                     fnd_file.put_line(
                        fnd_file.output,
                        '<plaja>'
                        || '<serie_i>'
                        || v_chr_trx_ser_code
                        || '</serie_i>'
                        || '<nr_i>'
                        || v_num_start
                        || '</nr_i>'
                        || '<serie_f>'
                        || v_chr_trx_ser_code
                        || '</serie_f>'
                        || '<nr_f>'
                        || v_num_end
                        || '</nr_f>'
                        || '</plaja>'
                     );
                     v_num_start := v_num_var(temp + 1);
                  end if;
               else

                  --fnd_file.put_line (fnd_file.LOG, 'Inside cur_ar_month_det 4');

                  fnd_file.put_line(
                     fnd_file.output,
                     '<plaja>'
                     || '<serie_i>'
                     || v_chr_trx_ser_code
                     || '</serie_i>'
                     || '<nr_i>'
                     || v_num_start
                     || '</nr_i>'
                     || '<serie_f>'
                     || v_chr_trx_ser_code
                     || '</serie_f>'
                     || '<nr_f>'
                     || v_num_end
                     || '</nr_f>'
                     || '</plaja>'
                  );
               end if;
            end loop;
         end loop;

           --fnd_file.put_line (fnd_file.LOG, 'Outside cur_ar_month_det 5');
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               'Exception while fetching section 2.1 : ' || sqlerrm
            );
      end;

      begin
         for rec_cur_ar_cred_memo in cur_ar_cred_memo(
            v_dte_start_date,
            v_dte_end_date
         ) loop
            --fnd_file.put_line (fnd_file.LOG, 'Inside cur_ar_cred_memo 1');
            fnd_file.put_line(
               fnd_file.output,
               '<detaliu_fact>'
               || '<tip_fact>1</tip_fact>'
               || '<serie>'
               || v_chr_trx_ser_code
               || '</serie>'
               || '<nr>'
               || rec_cur_ar_cred_memo.trx_number
               || '</nr></detaliu_fact>'
            );
         end loop;
          --fnd_file.put_line (fnd_file.LOG, 'Outside cur_ar_cred_memo 2');
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               ' Exception while fetching credit memos'
            );
      end;

      -- section to fetch total numbe rof invoices
      begin
         select count(distinct trx_number)
           into v_num_tot_inv
           from ra_customer_trx rct,
                ra_customer_trx_lines rctl,
                ar_vat_tax ar_tax,
                fnd_lookup_values flv1
          where 1 = 1
            and trx_date between v_dte_start_date and v_dte_end_date
            and ar_tax.vat_tax_id = rctl.vat_tax_id
            and rct.customer_trx_id = rctl.customer_trx_id
            and flv1.lookup_type = 'EMR PURCHASES VAL RO JFI'
            and flv1.language = userenv('lang')
            and nvl(
            flv1.enabled_flag,
            'N'
         ) = 'Y'
            and sysdate between nvl(
            flv1.start_date_active,
            sysdate
         ) and nvl(
            flv1.end_date_active,
            sysdate
         )
            and flv1.tag = 'L'
            and substr(
            flv1.meaning,
            5
         ) = ar_tax.tax_code;

        --fnd_file.put_line (fnd_file.LOG, 'While getting v_num_tot_inv');

      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               ' Exception while fetching total count of invoices'
            );
            v_num_tot_inv := 0;
      end;

      fnd_file.put_line(
         fnd_file.output,
         ' <fact_emise>'
         || v_num_tot_inv
         || ' </fact_emise>'
      );
      fnd_file.put_line(
         fnd_file.output,
         ' </facturi2>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '</i2></rezI>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '<date_deduc>'
      );

      -- Data retrieval for Section 4.1 in D394
      begin
         for rec_cur_ap_details in cur_ap_details(
            v_num_set_of_books,
            i_chr_exclusion_date,
            v_dte_start_date,
            v_dte_end_date,
            i_chr_comp_from,
            i_chr_comp_to
         ) loop
         --fnd_file.put_line (fnd_file.LOG, 'Inside cur_ap_details');
            fnd_file.put_line(
               fnd_file.output,
               '<deduc'
               || rec_cur_ap_details.tax_rate
               || '>'
               || rec_cur_ap_details.tax_amount
               || '</deduc'
               || rec_cur_ap_details.tax_rate
               || '>'
            );
         end loop;
         --fnd_file.put_line (fnd_file.LOG, 'Outside cur_ap_details');
      exception
         when others then
            fnd_file.put_line(
               fnd_file.log,
               'Exception occured while fetching data for Section 4.1 : ' || sqlerrm
            );
      end;

      fnd_file.put_line(
         fnd_file.output,
         '</date_deduc>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '<tip1>'
      );
      fnd_file.put_line(
         fnd_file.output,
         '<tip_partener>1</tip_partener>'
      );

      --fnd_file.put_line (fnd_file.LOG, 'Before opening cur_ar_ap_details');
      fnd_file.put_line(
         fnd_file.log,
         'v_num_set_of_books = ' || v_num_set_of_books
      );
      fnd_file.put_line(
         fnd_file.log,
         'i_chr_exclusion_date = ' || i_chr_exclusion_date
      );
      fnd_file.put_line(
         fnd_file.log,
         'v_dte_start_date = ' || v_dte_start_date
      );
      fnd_file.put_line(
         fnd_file.log,
         'v_dte_end_date = ' || v_dte_end_date
      );
      fnd_file.put_line(
         fnd_file.log,
         'i_chr_comp_from = ' || i_chr_comp_from
      );
      fnd_file.put_line(
         fnd_file.log,
         'i_chr_comp_to = ' || i_chr_comp_to
      );
      for rec_cur_ar_ap_details in cur_ar_ap_details(
         v_num_set_of_books,
         i_chr_exclusion_date,
         v_dte_start_date,
         v_dte_end_date,
         i_chr_comp_from,
         i_chr_comp_to
      ) loop
         --fnd_file.put_line (fnd_file.log, 'Inside cur_ar_ap_details 1');

         if (
            rec_cur_ar_ap_details.line_total <> 0
            and rec_cur_ar_ap_details.tax_total <> 0
         ) then
            --fnd_file.put_line (fnd_file.log, 'Inside cur_ar_ap_details 2');
            v_num_count := v_num_count + 1;
            fnd_file.put_line(
               fnd_file.output,
               '<sub1>'
               || chr(13)
               || '<sub2>'
               || chr(13)
               || '<ascunde_produs>0</ascunde_produs>'
               || chr(13)
               || '<seq2>'
               || v_num_count
               || '</seq2>'
               || chr(13)
               || '<denP>'
               || xxgl_convert_chars(rec_cur_ar_ap_details.operator_name)
               || '</denP>'
               || chr(13)
               || '<Tip>'
               || rec_cur_ar_ap_details.operation_type
               || '</Tip>'
               || chr(13)
               || '<cota>'
               || rec_cur_ar_ap_details.tax_rate
               || '</cota>'
               || chr(13)
               || '<nrfact>'
               || rec_cur_ar_ap_details.count_inv
               || '</nrfact>'
               || chr(13)
               || '<cuiP>'
               || replace(
                  replace(
                     replace(
                        replace(
                           rec_cur_ar_ap_details.vat_reg_num,
                           'RO',
                           ''
                        ),
                        'ro',
                        ''
                     ),
                     'Ro',
                     ''
                  ),
                  'rO',
                  ''
               )
               || '</cuiP>'
               || chr(13)
               || '<baza>'
               || rec_cur_ar_ap_details.line_total
               || '</baza>'
               || chr(13)
               || '<tva>'
               || rec_cur_ar_ap_details.tax_total
               || '</tva>'
               || chr(13)
               || '</sub2>'
               || chr(13)
               || '</sub1>'
            );
         end if;
      end loop;

       --fnd_file.put_line (fnd_file.log, 'Outside cur_ar_ap_details 3');
      fnd_file.put_line(
         fnd_file.output,
         '</tip1>'
      );


      -- fetching details of type partner 3

      for rec_cur_ar_ap_eu in cur_ar_ap_eu(
         v_num_set_of_books,
         i_chr_exclusion_date,
         v_dte_start_date,
         v_dte_end_date,
         i_chr_comp_from,
         i_chr_comp_to
      ) loop

         --fnd_file.put_line (fnd_file.log, 'Inside cur_ar_ap_eu 1');

         if (
            rec_cur_ar_ap_eu.line_total <> 0
            and rec_cur_ar_ap_eu.tax_total <> 0
         ) then
            --fnd_file.put_line (fnd_file.log, 'Inside cur_ar_ap_eu 2');
            v_num_chk_tip := v_num_chk_tip + 1;
            if v_num_chk_tip = 1 then
               fnd_file.put_line(
                  fnd_file.output,
                  '<tip1>'
               );
               fnd_file.put_line(
                  fnd_file.output,
                  '<tip_partener>3</tip_partener>'
               );
            end if;

            v_num_count := v_num_count + 1;
            fnd_file.put_line(
               fnd_file.log,
               'Opr Name : ' || rec_cur_ar_ap_eu.operator_name
            );
            fnd_file.put_line(
               fnd_file.log,
               'Opr Type : ' || rec_cur_ar_ap_eu.operation_type
            );
            fnd_file.put_line(
               fnd_file.output,
               '<sub1>'
               || chr(13)
               || '<sub2>'
               || chr(13)
               || '<ascunde_produs>0</ascunde_produs>'
               || chr(13)
               || '<seq2>'
               || v_num_count
               || '</seq2>'
               || chr(13)
               || '<denP>'
               || xxgl_convert_chars(rec_cur_ar_ap_eu.operator_name)
               || '</denP>'
               || chr(13)
               || '<Tip>'
               || rec_cur_ar_ap_eu.operation_type
               || '</Tip>'
               || chr(13)
               || '<cota>'
               || rec_cur_ar_ap_eu.tax_rate
               || '</cota>'
               || chr(13)
               || '<nrfact>'
               || rec_cur_ar_ap_eu.count_inv
               || '</nrfact>'
               || chr(13)
               || '<cuiP>'
               || replace(
                  replace(
                     replace(
                        replace(
                           rec_cur_ar_ap_eu.vat_reg_num,
                           'RO',
                           ''
                        ),
                        'ro',
                        ''
                     ),
                     'Ro',
                     ''
                  ),
                  'rO',
                  ''
               )
               || '</cuiP>'
               || chr(13)
               || '<baza>'
               || rec_cur_ar_ap_eu.line_total
               || '</baza>'
               || chr(13)
               || '<tva>'
               || rec_cur_ar_ap_eu.tax_total
               || '</tva>'
               || chr(13)
               || '</sub2>'
               || chr(13)
               || '</sub1>'
            );
         end if;
      end loop;

      --fnd_file.put_line (fnd_file.log, 'Outside cur_ar_ap_eu 3');
      if v_num_chk_tip > 0 then
         fnd_file.put_line(
            fnd_file.output,
            '</tip1>'
         );
      end if;

      -- fetching details of type partner 4

      v_num_chk_tip := 0;
      for rec_cur_ar_ap_non_eu in cur_ar_ap_non_eu(
         v_num_set_of_books,
         i_chr_exclusion_date,
         v_dte_start_date,
         v_dte_end_date,
         i_chr_comp_from,
         i_chr_comp_to
      ) loop
         if (
            rec_cur_ar_ap_non_eu.line_total <> 0
            and rec_cur_ar_ap_non_eu.tax_total <> 0
         ) then
            v_num_chk_tip := v_num_chk_tip + 1;
            if v_num_chk_tip = 1 then
               fnd_file.put_line(
                  fnd_file.output,
                  '<tip1>'
               );
               fnd_file.put_line(
                  fnd_file.output,
                  '<tip_partener>4</tip_partener>'
               );
            end if;
            v_num_count := v_num_count + 1;
            fnd_file.put_line(
               fnd_file.output,
               '<sub1>'
               || chr(13)
               || '<sub2>'
               || chr(13)
               || '<ascunde_produs>0</ascunde_produs>'
               || chr(13)
               || '<seq2>'
               || v_num_count
               || '</seq2>'
               || chr(13)
               || '<denP>'
               || xxgl_convert_chars(rec_cur_ar_ap_non_eu.operator_name)
               || '</denP>'
               || chr(13)
               || '<Tip>'
               || rec_cur_ar_ap_non_eu.operation_type
               || '</Tip>'
               || chr(13)
               || '<cota>'
               || rec_cur_ar_ap_non_eu.tax_rate
               || '</cota>'
               || chr(13)
               || '<nrfact>'
               || rec_cur_ar_ap_non_eu.count_inv
               || '</nrfact>'
               || chr(13)
               || '<cuiP>'
               || replace(
                  replace(
                     replace(
                        replace(
                           rec_cur_ar_ap_non_eu.vat_reg_num,
                           'RO',
                           ''
                        ),
                        'ro',
                        ''
                     ),
                     'Ro',
                     ''
                  ),
                  'rO',
                  ''
               )
               || '</cuiP>'
               || chr(13)
               || '<baza>'
               || rec_cur_ar_ap_non_eu.line_total
               || '</baza>'
               || chr(13)
               || '<tva>'
               || rec_cur_ar_ap_non_eu.tax_total
               || '</tva>'
               || chr(13)
               || '</sub2>'
               || chr(13)
               || '</sub1>'
            );
         end if;
      end loop;
      if v_num_chk_tip > 0 then
         fnd_file.put_line(
            fnd_file.output,
            '</tip1>'
         );
      end if;

      fnd_file.put_line(
         fnd_file.output,
         '</form1>'
      );
   exception
      when others then
         o_chr_errbuf := 'Warning';
         o_num_retcode := 1;
         fnd_file.put_line(
            fnd_file.log,
            'Exception in XXGL_EXTRACT_DETAILS Procedure : ' || sqlerrm
         );
   end;

   function xxgl_convert_chars (
      i_chr_text in varchar2
   ) return varchar2 is
      v_chr_text varchar2(240) := null;
   begin
      select replace(
         replace(
            replace(
               replace(
                  i_chr_text,
                  '&',
                  '#####'
               ),
               '<',
               '&' || 'lt;'
            ),
            '>',
            '&' || 'gt;'
         ),
         '#####',
         '&' || 'amp;'
      )
        into v_chr_text
        from dual;

      return v_chr_text;
   exception
      when others then
         fnd_file.put_line(
            fnd_file.log,
            'Exception occured while converting characters : ' || sqlerrm
         );
         return i_chr_text;
   end xxgl_convert_chars;

   function xxgl_split_items_func (
      p_clob_list     in clob,
      p_chr_delimiter in varchar2 default ','
   ) return v_tbl_num_array as
      splitted          v_tbl_num_array := v_tbl_num_array();
      i                 pls_integer := 0;
      p_clob_input_list clob := p_clob_list;
   begin
      loop
         i := instr(
            p_clob_input_list,
            p_chr_delimiter
         );
         if i > 1 then
            splitted.extend(1);
            splitted(splitted.last) := dbms_lob.substr(
               p_clob_input_list,
               i - 1,
               1
            );
            p_clob_input_list := dbms_lob.substr(
               p_clob_input_list,
               (length(p_clob_input_list) - i),
               i + 1
            );
         else
            splitted.extend(1);
            splitted(splitted.last) := dbms_lob.substr(p_clob_input_list);
            return splitted;
         end if;
      end loop;
   end;
end xxgl_pursaleswro_ro_pkg;
/