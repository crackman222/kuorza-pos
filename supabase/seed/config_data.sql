-- Menu and config rows as of 2026-12-03 (scripts/dump-schema.sh). No
-- transactions, people or money in here. shelf_items carries its stock
-- count at dump time — correct it in Katalog after loading if needed.

--
-- PostgreSQL database dump
--

\restrict JGEQ8P6J9U9qSs2CjPshOOGnKasT3NvmVUNAHteUzP7oW1nxeoEQdajpKVQmFh7

-- Dumped from database version 17.6
-- Dumped by pg_dump version 17.12

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Data for Name: services; Type: TABLE DATA; Schema: public; Owner: -
--

COPY "public"."services" ("id", "name", "price", "requires_vehicle", "promo_price", "sort_order") FROM stdin;
1	Cuci Motor 	15000.00	t	\N	0
2	Cuci Mobil	45000.00	t	\N	0
3	Poles Body	250000.00	t	\N	0
4	Coating Kaca	100000.00	t	\N	0
5	Cuci Helm	20000.00	f	\N	0
7	Motor Basic Wash - M	30000.00	t	25000	102
8	Motor Basic Wash - L	35000.00	t	30000	103
9	Motor Basic Wash - XL	45000.00	t	35000	104
10	Motor Premium Wash - S	35000.00	t	30000	111
11	Motor Premium Wash - M	40000.00	t	35000	112
12	Motor Premium Wash - L	45000.00	t	40000	113
13	Motor Premium Wash - XL	50000.00	t	45000	114
14	Motor Premium+ Wash - S	45000.00	t	40000	121
15	Motor Premium+ Wash - M	55000.00	t	45000	122
16	Motor Premium+ Wash - L	65000.00	t	50000	123
17	Motor Premium+ Wash - XL	75000.00	t	55000	124
18	Motor Ojek Online - M	15000.00	t	\N	131
19	Motor Ojek Online - L	18000.00	t	\N	132
20	Motor Express Polish - S	300000.00	t	270000	141
21	Motor Express Polish - M	350000.00	t	300000	142
22	Motor Express Polish - L	400000.00	t	350000	143
23	Motor Express Polish - XL	450000.00	t	425000	144
24	Motor Full Polish - S	600000.00	t	500000	151
25	Motor Full Polish - M	700000.00	t	600000	152
26	Motor Full Polish - L	800000.00	t	700000	153
27	Motor Full Polish - XL	900000.00	t	850000	154
28	Motor Coating - S	1200000.00	t	1050000	161
29	Motor Coating - M	1400000.00	t	1250000	162
30	Motor Coating - L	1600000.00	t	1450000	163
31	Motor Coating - XL	1800000.00	t	1650000	164
32	Mobil Premium Wash - S	70000.00	t	60000	201
33	Mobil Premium Wash - M	80000.00	t	70000	202
34	Mobil Premium Wash - L	90000.00	t	80000	203
35	Mobil Premium Wash - XL	100000.00	t	90000	204
36	Mobil Express Polish - S	800000.00	t	750000	211
37	Mobil Express Polish - M	850000.00	t	800000	212
38	Mobil Express Polish - L	900000.00	t	850000	213
39	Mobil Express Polish - XL	950000.00	t	900000	214
40	Mobil Full Polish - S	1300000.00	t	1150000	221
41	Mobil Full Polish - M	1400000.00	t	1250000	222
42	Mobil Full Polish - L	1500000.00	t	1350000	223
43	Mobil Full Polish - XL	1600000.00	t	1450000	224
44	Mobil Coating - S	1200000.00	t	1050000	231
45	Mobil Coating - M	1400000.00	t	1250000	232
46	Mobil Coating - L	1600000.00	t	1450000	233
47	Mobil Coating - XL	1800000.00	t	1650000	234
48	Helm Quick Wash - Non Branded	15000.00	f	\N	301
49	Helm Quick Wash - Branded	25000.00	f	\N	302
50	Helm Spa - Non Branded	40000.00	f	\N	311
51	Helm Spa - Branded	80000.00	f	60000	312
52	Helm Polish - Non Branded	55000.00	f	\N	321
53	Helm Polish - Branded	75000.00	f	\N	322
54	Helm Coating - Non Branded	175000.00	f	\N	331
55	Helm Coating - Branded	325000.00	f	250000	332
6	Motor Basic Wash - S	25000.00	t	20000	101
\.


--
-- Data for Name: service_wage_rates; Type: TABLE DATA; Schema: public; Owner: -
--

COPY "public"."service_wage_rates" ("service_id", "wage_amount", "updated_at") FROM stdin;
2	15000	2026-09-14 04:31:00.214+00
1	7000	2026-09-15 05:11:04.764+00
6	7000	2026-11-18 04:34:27.292+00
7	7000	2026-11-18 04:34:30.036+00
8	7000	2026-11-18 04:34:34.809+00
9	7000	2026-11-18 04:34:37.382+00
10	7000	2026-11-18 04:34:40.076+00
11	7000	2026-11-18 04:34:42.668+00
12	7000	2026-11-18 04:34:45.743+00
13	7000	2026-11-18 04:34:49.132+00
14	7000	2026-11-18 04:34:54.261+00
15	7000	2026-11-18 04:34:56.986+00
16	7000	2026-11-18 04:34:59.972+00
17	7000	2026-11-18 04:35:02.45+00
18	7000	2026-11-18 04:35:08.248+00
19	7000	2026-11-18 04:35:10.242+00
35	30000	2026-11-19 02:32:13.111+00
32	30000	2026-11-19 02:32:15.107+00
33	30000	2026-11-19 02:32:23.42+00
34	30000	2026-11-19 02:32:26.31+00
36	30000	2026-11-19 02:32:29.089+00
37	30000	2026-11-19 02:32:49.314+00
38	30000	2026-11-19 02:32:52.194+00
39	30000	2026-11-19 02:32:54.653+00
40	30000	2026-11-19 02:32:59.178+00
41	30000	2026-11-19 02:33:01.459+00
42	30000	2026-11-19 02:33:04.022+00
43	30000	2026-11-19 02:33:06.152+00
44	30000	2026-11-19 02:33:08.009+00
45	30000	2026-11-19 02:33:09.834+00
46	30000	2026-11-19 02:33:11.746+00
47	30000	2026-11-19 02:33:13.961+00
\.


--
-- Data for Name: shelf_items; Type: TABLE DATA; Schema: public; Owner: -
--

COPY "public"."shelf_items" ("id", "name", "price", "stock", "is_active", "created_at") FROM stdin;
4	Parfum Mobil Vanilla	25000	0	t	2026-11-16 02:40:35.064026+00
5	tom pearl's fudge	1000000	6	t	2026-11-17 03:17:13.863054+00
\.


--
-- Data for Name: wage_settings; Type: TABLE DATA; Schema: public; Owner: -
--

COPY "public"."wage_settings" ("key", "value", "updated_at") FROM stdin;
meal_allowance	10000	2026-11-18 03:27:54.259294+00
kasbon_repay_percent	40	2026-11-18 04:04:01.541979+00
\.


--
-- Name: services_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('"public"."services_id_seq"', 55, true);


--
-- Name: shelf_items_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('"public"."shelf_items_id_seq"', 5, true);


--
-- PostgreSQL database dump complete
--

\unrestrict JGEQ8P6J9U9qSs2CjPshOOGnKasT3NvmVUNAHteUzP7oW1nxeoEQdajpKVQmFh7

