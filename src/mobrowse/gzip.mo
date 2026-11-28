## Pure-Mo RFC 1951 DEFLATE, RFC 1952 gzip, and RFC 1950 zlib decompression with table-driven Huffman decoding.
module Mobrowse.Gzip
expose default_max_output_bytes,
CrcTables,
gzip_isize_hint,
crc32,
adler32,
inflate_raw,
decompress_gzip,
decompress_gzip_prefix,
decompress_zlib,
decompress_deflate,
decompress_http,
decompress_http_with_crc_table
use Mobrowse.CrcTables

## Default decompressed payload cap (512 KiB) to guard against compression bombs.
default_max_output_bytes = 524288

zero_byte = 0.to_byte or stop "zero_byte"

byte_table = (
  Bytes.from_hex(
    "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"
  ) or
    stop "byte_table"
)
  .to_list

pow2_table = [
  1,
  2,
  4,
  8,
  16,
  32,
  64,
  128,
  256,
  512,
  1024,
  2048,
  4096,
  8192,
  16384,
  32768,
  65536,
  131072,
  262144,
  524288,
  1048576,
  2097152,
  4194304,
  8388608,
  16777216,
  33554432,
  67108864,
  134217728,
  268435456,
  536870912,
  1073741824,
  2147483648,
  4294967296,
  8589934592,
  17179869184,
  34359738368,
  68719476736,
  137438953472,
  274877906944,
  549755813888,
  1099511627776,
  2199023255552,
  4398046511104,
  8796093022208,
  17592186044416,
  35184372088832,
  70368744177664,
  140737488355328,
  281474976710656,
  562949953421312,
  1125899906842624,
  2251799813685248,
  4503599627370496,
  9007199254740992,
  18014398509481984,
  36028797018963968,
  72057594037927936,
  144115188075855872,
  288230376151711744,
  576460752303423488,
  1152921504606846976
]

xor4_table = [
  0,
  1,
  2,
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  11,
  12,
  13,
  14,
  15,
  1,
  0,
  3,
  2,
  5,
  4,
  7,
  6,
  9,
  8,
  11,
  10,
  13,
  12,
  15,
  14,
  2,
  3,
  0,
  1,
  6,
  7,
  4,
  5,
  10,
  11,
  8,
  9,
  14,
  15,
  12,
  13,
  3,
  2,
  1,
  0,
  7,
  6,
  5,
  4,
  11,
  10,
  9,
  8,
  15,
  14,
  13,
  12,
  4,
  5,
  6,
  7,
  0,
  1,
  2,
  3,
  12,
  13,
  14,
  15,
  8,
  9,
  10,
  11,
  5,
  4,
  7,
  6,
  1,
  0,
  3,
  2,
  13,
  12,
  15,
  14,
  9,
  8,
  11,
  10,
  6,
  7,
  4,
  5,
  2,
  3,
  0,
  1,
  14,
  15,
  12,
  13,
  10,
  11,
  8,
  9,
  7,
  6,
  5,
  4,
  3,
  2,
  1,
  0,
  15,
  14,
  13,
  12,
  11,
  10,
  9,
  8,
  8,
  9,
  10,
  11,
  12,
  13,
  14,
  15,
  0,
  1,
  2,
  3,
  4,
  5,
  6,
  7,
  9,
  8,
  11,
  10,
  13,
  12,
  15,
  14,
  1,
  0,
  3,
  2,
  5,
  4,
  7,
  6,
  10,
  11,
  8,
  9,
  14,
  15,
  12,
  13,
  2,
  3,
  0,
  1,
  6,
  7,
  4,
  5,
  11,
  10,
  9,
  8,
  15,
  14,
  13,
  12,
  3,
  2,
  1,
  0,
  7,
  6,
  5,
  4,
  12,
  13,
  14,
  15,
  8,
  9,
  10,
  11,
  4,
  5,
  6,
  7,
  0,
  1,
  2,
  3,
  13,
  12,
  15,
  14,
  9,
  8,
  11,
  10,
  5,
  4,
  7,
  6,
  1,
  0,
  3,
  2,
  14,
  15,
  12,
  13,
  10,
  11,
  8,
  9,
  6,
  7,
  4,
  5,
  2,
  3,
  0,
  1,
  15,
  14,
  13,
  12,
  11,
  10,
  9,
  8,
  7,
  6,
  5,
  4,
  3,
  2,
  1,
  0
]

xor4_sh_table = [
  0,
  16,
  32,
  48,
  64,
  80,
  96,
  112,
  128,
  144,
  160,
  176,
  192,
  208,
  224,
  240,
  16,
  0,
  48,
  32,
  80,
  64,
  112,
  96,
  144,
  128,
  176,
  160,
  208,
  192,
  240,
  224,
  32,
  48,
  0,
  16,
  96,
  112,
  64,
  80,
  160,
  176,
  128,
  144,
  224,
  240,
  192,
  208,
  48,
  32,
  16,
  0,
  112,
  96,
  80,
  64,
  176,
  160,
  144,
  128,
  240,
  224,
  208,
  192,
  64,
  80,
  96,
  112,
  0,
  16,
  32,
  48,
  192,
  208,
  224,
  240,
  128,
  144,
  160,
  176,
  80,
  64,
  112,
  96,
  16,
  0,
  48,
  32,
  208,
  192,
  240,
  224,
  144,
  128,
  176,
  160,
  96,
  112,
  64,
  80,
  32,
  48,
  0,
  16,
  224,
  240,
  192,
  208,
  160,
  176,
  128,
  144,
  112,
  96,
  80,
  64,
  48,
  32,
  16,
  0,
  240,
  224,
  208,
  192,
  176,
  160,
  144,
  128,
  128,
  144,
  160,
  176,
  192,
  208,
  224,
  240,
  0,
  16,
  32,
  48,
  64,
  80,
  96,
  112,
  144,
  128,
  176,
  160,
  208,
  192,
  240,
  224,
  16,
  0,
  48,
  32,
  80,
  64,
  112,
  96,
  160,
  176,
  128,
  144,
  224,
  240,
  192,
  208,
  32,
  48,
  0,
  16,
  96,
  112,
  64,
  80,
  176,
  160,
  144,
  128,
  240,
  224,
  208,
  192,
  48,
  32,
  16,
  0,
  112,
  96,
  80,
  64,
  192,
  208,
  224,
  240,
  128,
  144,
  160,
  176,
  64,
  80,
  96,
  112,
  0,
  16,
  32,
  48,
  208,
  192,
  240,
  224,
  144,
  128,
  176,
  160,
  80,
  64,
  112,
  96,
  16,
  0,
  48,
  32,
  224,
  240,
  192,
  208,
  160,
  176,
  128,
  144,
  96,
  112,
  64,
  80,
  32,
  48,
  0,
  16,
  240,
  224,
  208,
  192,
  176,
  160,
  144,
  128,
  112,
  96,
  80,
  64,
  48,
  32,
  16,
  0
]

crc32_raw = [
  0,
  1996959894,
  3993919788,
  2567524794,
  124634137,
  1886057615,
  3915621685,
  2657392035,
  249268274,
  2044508324,
  3772115230,
  2547177864,
  162941995,
  2125561021,
  3887607047,
  2428444049,
  498536548,
  1789927666,
  4089016648,
  2227061214,
  450548861,
  1843258603,
  4107580753,
  2211677639,
  325883990,
  1684777152,
  4251122042,
  2321926636,
  335633487,
  1661365465,
  4195302755,
  2366115317,
  997073096,
  1281953886,
  3579855332,
  2724688242,
  1006888145,
  1258607687,
  3524101629,
  2768942443,
  901097722,
  1119000684,
  3686517206,
  2898065728,
  853044451,
  1172266101,
  3705015759,
  2882616665,
  651767980,
  1373503546,
  3369554304,
  3218104598,
  565507253,
  1454621731,
  3485111705,
  3099436303,
  671266974,
  1594198024,
  3322730930,
  2970347812,
  795835527,
  1483230225,
  3244367275,
  3060149565,
  1994146192,
  31158534,
  2563907772,
  4023717930,
  1907459465,
  112637215,
  2680153253,
  3904427059,
  2013776290,
  251722036,
  2517215374,
  3775830040,
  2137656763,
  141376813,
  2439277719,
  3865271297,
  1802195444,
  476864866,
  2238001368,
  4066508878,
  1812370925,
  453092731,
  2181625025,
  4111451223,
  1706088902,
  314042704,
  2344532202,
  4240017532,
  1658658271,
  366619977,
  2362670323,
  4224994405,
  1303535960,
  984961486,
  2747007092,
  3569037538,
  1256170817,
  1037604311,
  2765210733,
  3554079995,
  1131014506,
  879679996,
  2909243462,
  3663771856,
  1141124467,
  855842277,
  2852801631,
  3708648649,
  1342533948,
  654459306,
  3188396048,
  3373015174,
  1466479909,
  544179635,
  3110523913,
  3462522015,
  1591671054,
  702138776,
  2966460450,
  3352799412,
  1504918807,
  783551873,
  3082640443,
  3233442989,
  3988292384,
  2596254646,
  62317068,
  1957810842,
  3939845945,
  2647816111,
  81470997,
  1943803523,
  3814918930,
  2489596804,
  225274430,
  2053790376,
  3826175755,
  2466906013,
  167816743,
  2097651377,
  4027552580,
  2265490386,
  503444072,
  1762050814,
  4150417245,
  2154129355,
  426522225,
  1852507879,
  4275313526,
  2312317920,
  282753626,
  1742555852,
  4189708143,
  2394877945,
  397917763,
  1622183637,
  3604390888,
  2714866558,
  953729732,
  1340076626,
  3518719985,
  2797360999,
  1068828381,
  1219638859,
  3624741850,
  2936675148,
  906185462,
  1090812512,
  3747672003,
  2825379669,
  829329135,
  1181335161,
  3412177804,
  3160834842,
  628085408,
  1382605366,
  3423369109,
  3138078467,
  570562233,
  1426400815,
  3317316542,
  2998733608,
  733239954,
  1555261956,
  3268935591,
  3050360625,
  752459403,
  1541320221,
  2607071920,
  3965973030,
  1969922972,
  40735498,
  2617837225,
  3943577151,
  1913087877,
  83908371,
  2512341634,
  3803740692,
  2075208622,
  213261112,
  2463272603,
  3855990285,
  2094854071,
  198958881,
  2262029012,
  4057260610,
  1759359992,
  534414190,
  2176718541,
  4139329115,
  1873836001,
  414664567,
  2282248934,
  4279200368,
  1711684554,
  285281116,
  2405801727,
  4167216745,
  1634467795,
  376229701,
  2685067896,
  3608007406,
  1308918612,
  956543938,
  2808555105,
  3495958263,
  1231636301,
  1047427035,
  2932959818,
  3654703836,
  1088359270,
  936918000,
  2847714899,
  3736837829,
  1202900863,
  817233897,
  3183342108,
  3401237130,
  1404277552,
  615818150,
  3134207493,
  3453421203,
  1423857449,
  601450431,
  3009837614,
  3294710456,
  1567103746,
  711928724,
  3020668471,
  3272380065,
  1510334235,
  755167117
]

struct CrcTables
  ready?: Bool
end

fn build_crc_tables() : CrcTables
  CrcTables(ready?: true)
end

fn crc32_nibble_from(data: Bytes, start_i: Int, c0: Int, c1: Int, c2: Int, c3: Int) : Int
  x4 = xor4_table
  x4sh = xor4_sh_table
  raw = crc32_raw
  zb = zero_byte
  var n0 = (c0 % 16) * 16
  var n1 = (c0 / 16) * 16
  var n2 = (c1 % 16) * 16
  var n3 = (c1 / 16) * 16
  var n4 = (c2 % 16) * 16
  var n5 = (c2 / 16) * 16
  var n6 = (c3 % 16) * 16
  var n7 = (c3 / 16) * 16
  n = data.size
  var i = start_i
  while i + 4 <= n
    w = data.u32_be_at(i) or 0
    hi16 = w / 65536
    lo16 = w % 65536

    b0 = hi16 / 256
    idx0 = (x4.get(n1 + (b0 / 16)) or 0) * 16 + (x4.get(n0 + (b0 % 16)) or 0)
    tr0 = raw.get(idx0) or 0
    n0 = x4sh.get(n2 + (tr0 % 16)) or 0
    tr0_1 = tr0 / 16
    n1 = x4sh.get(n3 + (tr0_1 % 16)) or 0
    tr0_2 = tr0_1 / 16
    n2 = x4sh.get(n4 + (tr0_2 % 16)) or 0
    tr0_3 = tr0_2 / 16
    n3 = x4sh.get(n5 + (tr0_3 % 16)) or 0
    tr0_4 = tr0_3 / 16
    n4 = x4sh.get(n6 + (tr0_4 % 16)) or 0
    tr0_5 = tr0_4 / 16
    n5 = x4sh.get(n7 + (tr0_5 % 16)) or 0
    tr0_6 = tr0_5 / 16
    n6 = (tr0_6 % 16) * 16
    n7 = (tr0_6 / 16) * 16

    b1 = hi16 % 256
    idx1 = (x4.get(n1 + (b1 / 16)) or 0) * 16 + (x4.get(n0 + (b1 % 16)) or 0)
    tr1 = raw.get(idx1) or 0
    n0 = x4sh.get(n2 + (tr1 % 16)) or 0
    tr1_1 = tr1 / 16
    n1 = x4sh.get(n3 + (tr1_1 % 16)) or 0
    tr1_2 = tr1_1 / 16
    n2 = x4sh.get(n4 + (tr1_2 % 16)) or 0
    tr1_3 = tr1_2 / 16
    n3 = x4sh.get(n5 + (tr1_3 % 16)) or 0
    tr1_4 = tr1_3 / 16
    n4 = x4sh.get(n6 + (tr1_4 % 16)) or 0
    tr1_5 = tr1_4 / 16
    n5 = x4sh.get(n7 + (tr1_5 % 16)) or 0
    tr1_6 = tr1_5 / 16
    n6 = (tr1_6 % 16) * 16
    n7 = (tr1_6 / 16) * 16

    b2 = lo16 / 256
    idx2 = (x4.get(n1 + (b2 / 16)) or 0) * 16 + (x4.get(n0 + (b2 % 16)) or 0)
    tr2 = raw.get(idx2) or 0
    n0 = x4sh.get(n2 + (tr2 % 16)) or 0
    tr2_1 = tr2 / 16
    n1 = x4sh.get(n3 + (tr2_1 % 16)) or 0
    tr2_2 = tr2_1 / 16
    n2 = x4sh.get(n4 + (tr2_2 % 16)) or 0
    tr2_3 = tr2_2 / 16
    n3 = x4sh.get(n5 + (tr2_3 % 16)) or 0
    tr2_4 = tr2_3 / 16
    n4 = x4sh.get(n6 + (tr2_4 % 16)) or 0
    tr2_5 = tr2_4 / 16
    n5 = x4sh.get(n7 + (tr2_5 % 16)) or 0
    tr2_6 = tr2_5 / 16
    n6 = (tr2_6 % 16) * 16
    n7 = (tr2_6 / 16) * 16

    b3 = lo16 % 256
    idx3 = (x4.get(n1 + (b3 / 16)) or 0) * 16 + (x4.get(n0 + (b3 % 16)) or 0)
    tr3 = raw.get(idx3) or 0
    n0 = x4sh.get(n2 + (tr3 % 16)) or 0
    tr3_1 = tr3 / 16
    n1 = x4sh.get(n3 + (tr3_1 % 16)) or 0
    tr3_2 = tr3_1 / 16
    n2 = x4sh.get(n4 + (tr3_2 % 16)) or 0
    tr3_3 = tr3_2 / 16
    n3 = x4sh.get(n5 + (tr3_3 % 16)) or 0
    tr3_4 = tr3_3 / 16
    n4 = x4sh.get(n6 + (tr3_4 % 16)) or 0
    tr3_5 = tr3_4 / 16
    n5 = x4sh.get(n7 + (tr3_5 % 16)) or 0
    tr3_6 = tr3_5 / 16
    n6 = (tr3_6 % 16) * 16
    n7 = (tr3_6 / 16) * 16
    i += 4
  end
  while i < n
    b = (data.get(i) or zb).to_int
    idx = (x4.get(n1 + (b / 16)) or 0) * 16 + (x4.get(n0 + (b % 16)) or 0)
    t = raw.get(idx) or 0
    n0 = x4sh.get(n2 + (t % 16)) or 0
    t1 = t / 16
    n1 = x4sh.get(n3 + (t1 % 16)) or 0
    t2 = t1 / 16
    n2 = x4sh.get(n4 + (t2 % 16)) or 0
    t3 = t2 / 16
    n3 = x4sh.get(n5 + (t3 % 16)) or 0
    t4 = t3 / 16
    n4 = x4sh.get(n6 + (t4 % 16)) or 0
    t5 = t4 / 16
    n5 = x4sh.get(n7 + (t5 % 16)) or 0
    t6 = t5 / 16
    n6 = (t6 % 16) * 16
    n7 = (t6 / 16) * 16
    i += 1
  end
  (15 - n0 / 16) +
    (15 - n1 / 16) * 16 +
    (15 - n2 / 16) * 256 +
    (15 - n3 / 16) * 4096 +
    (15 - n4 / 16) * 65536 +
    (15 - n5 / 16) * 1048576 +
    (15 - n6 / 16) * 16777216 +
    (15 - n7 / 16) * 268435456
end

fn crc32_nibble(data: Bytes) : Int
  crc32_nibble_from(data, 0, 255, 255, 255, 255)
end

fn crc32_swar(data: Bytes) : Int
  t0 = CrcTables.t0
  t1 = CrcTables.t1
  t2 = CrcTables.t2
  t3 = CrcTables.t3
  t4 = CrcTables.t4
  t5 = CrcTables.t5
  t6 = CrcTables.t6
  t7 = CrcTables.t7
  t8 = CrcTables.t8
  t9 = CrcTables.t9
  t10 = CrcTables.t10
  t11 = CrcTables.t11
  t12 = CrcTables.t12
  t13 = CrcTables.t13
  t14 = CrcTables.t14
  t15 = CrcTables.t15
  t16 = CrcTables.t16
  t17 = CrcTables.t17
  t18 = CrcTables.t18
  t19 = CrcTables.t19
  t20 = CrcTables.t20
  t21 = CrcTables.t21
  t22 = CrcTables.t22
  t23 = CrcTables.t23
  u2 = CrcTables.unswar2
  z3 = (0, 0, 0)

  var c0 = 255
  var c1 = 255
  var c2 = 255
  var c3 = 255
  n = data.size
  var i = 0
  while i + 24 <= n
    w0 = data.u32_be_at(i) or 0
    w1 = data.u32_be_at(i + 4) or 0
    w2 = data.u32_be_at(i + 8) or 0
    w3 = data.u32_be_at(i + 12) or 0
    w4 = data.u32_be_at(i + 16) or 0
    w5 = data.u32_be_at(i + 20) or 0

    h0 = w0 / 65536
    l0 = w0 % 65536
    h1 = w1 / 65536
    l1 = w1 % 65536
    h2 = w2 / 65536
    l2 = w2 % 65536
    h3 = w3 / 65536
    l3 = w3 % 65536
    h4 = w4 / 65536
    l4 = w4 % 65536
    h5 = w5 / 65536
    l5 = w5 % 65536

    (sc0_0, sc0_1, sc0_2) = t23.get(c0) or z3
    (sc1_0, sc1_1, sc1_2) = t22.get(c1) or z3
    (sc2_0, sc2_1, sc2_2) = t21.get(c2) or z3
    (sc3_0, sc3_1, sc3_2) = t20.get(c3) or z3

    (d0_0, d0_1, d0_2) = t23.get(h0 / 256) or z3
    (d1_0, d1_1, d1_2) = t22.get(h0 % 256) or z3
    (d2_0, d2_1, d2_2) = t21.get(l0 / 256) or z3
    (d3_0, d3_1, d3_2) = t20.get(l0 % 256) or z3
    (d4_0, d4_1, d4_2) = t19.get(h1 / 256) or z3
    (d5_0, d5_1, d5_2) = t18.get(h1 % 256) or z3
    (d6_0, d6_1, d6_2) = t17.get(l1 / 256) or z3
    (d7_0, d7_1, d7_2) = t16.get(l1 % 256) or z3
    (d8_0, d8_1, d8_2) = t15.get(h2 / 256) or z3
    (d9_0, d9_1, d9_2) = t14.get(h2 % 256) or z3
    (d10_0, d10_1, d10_2) = t13.get(l2 / 256) or z3
    (d11_0, d11_1, d11_2) = t12.get(l2 % 256) or z3
    (d12_0, d12_1, d12_2) = t11.get(h3 / 256) or z3
    (d13_0, d13_1, d13_2) = t10.get(h3 % 256) or z3
    (d14_0, d14_1, d14_2) = t9.get(l3 / 256) or z3
    (d15_0, d15_1, d15_2) = t8.get(l3 % 256) or z3
    (d16_0, d16_1, d16_2) = t7.get(h4 / 256) or z3
    (d17_0, d17_1, d17_2) = t6.get(h4 % 256) or z3
    (d18_0, d18_1, d18_2) = t5.get(l4 / 256) or z3
    (d19_0, d19_1, d19_2) = t4.get(l4 % 256) or z3
    (d20_0, d20_1, d20_2) = t3.get(h5 / 256) or z3
    (d21_0, d21_1, d21_2) = t2.get(h5 % 256) or z3
    (d22_0, d22_1, d22_2) = t1.get(l5 / 256) or z3
    (d23_0, d23_1, d23_2) = t0.get(l5 % 256) or z3

    s0 = sc0_0 +
      sc1_0 +
      sc2_0 +
      sc3_0 +
      d0_0 +
      d1_0 +
      d2_0 +
      d3_0 +
      d4_0 +
      d5_0 +
      d6_0 +
      d7_0 +
      d8_0 +
      d9_0 +
      d10_0 +
      d11_0 +
      d12_0 +
      d13_0 +
      d14_0 +
      d15_0 +
      d16_0 +
      d17_0 +
      d18_0 +
      d19_0 +
      d20_0 +
      d21_0 +
      d22_0 +
      d23_0
    s1 = sc0_1 +
      sc1_1 +
      sc2_1 +
      sc3_1 +
      d0_1 +
      d1_1 +
      d2_1 +
      d3_1 +
      d4_1 +
      d5_1 +
      d6_1 +
      d7_1 +
      d8_1 +
      d9_1 +
      d10_1 +
      d11_1 +
      d12_1 +
      d13_1 +
      d14_1 +
      d15_1 +
      d16_1 +
      d17_1 +
      d18_1 +
      d19_1 +
      d20_1 +
      d21_1 +
      d22_1 +
      d23_1
    s2 = sc0_2 +
      sc1_2 +
      sc2_2 +
      sc3_2 +
      d0_2 +
      d1_2 +
      d2_2 +
      d3_2 +
      d4_2 +
      d5_2 +
      d6_2 +
      d7_2 +
      d8_2 +
      d9_2 +
      d10_2 +
      d11_2 +
      d12_2 +
      d13_2 +
      d14_2 +
      d15_2 +
      d16_2 +
      d17_2 +
      d18_2 +
      d19_2 +
      d20_2 +
      d21_2 +
      d22_2 +
      d23_2

    p0 = u2.get(s0 % 1024) or 0
    q0 = s0 / 1024
    p1 = u2.get(q0 % 1024) or 0
    q1 = q0 / 1024
    p2 = u2.get(q1 % 1024) or 0
    q2 = q1 / 1024
    p3 = u2.get(q2 % 1024) or 0
    q3 = q2 / 1024
    p4 = u2.get(q3 % 1024) or 0
    p5 = u2.get(q3 / 1024) or 0
    c0 = p0 + p1 * 4 + p2 * 16 + p3 * 64
    c1_lo = p4 + p5 * 4

    r0 = u2.get(s1 % 1024) or 0
    t_q0 = s1 / 1024
    r1 = u2.get(t_q0 % 1024) or 0
    t_q1 = t_q0 / 1024
    r2 = u2.get(t_q1 % 1024) or 0
    t_q2 = t_q1 / 1024
    r3 = u2.get(t_q2 % 1024) or 0
    t_q3 = t_q2 / 1024
    r4 = u2.get(t_q3 % 1024) or 0
    r5 = u2.get(t_q3 / 1024) or 0
    c1 = c1_lo + r0 * 16 + r1 * 64
    c2 = r2 + r3 * 4 + r4 * 16 + r5 * 64

    v0 = u2.get(s2 % 1024) or 0
    u_q0 = s2 / 1024
    v1 = u2.get(u_q0 % 1024) or 0
    u_q1 = u_q0 / 1024
    v2 = u2.get(u_q1 % 1024) or 0
    v3 = u2.get(u_q1 / 1024) or 0
    c3 = v0 + v1 * 4 + v2 * 16 + v3 * 64

    i += 24
  end
  crc32_nibble_from(data, i, c0, c1, c2, c3)
end

fn crc32_swar_with_tables(data: Bytes, _tbl: CrcTables) : Int
  crc32_swar(data)
end

fn crc32_large(data: Bytes) : Int
  crc32_swar(data)
end

## Computes IEEE 802.3 CRC-32 checksum over `data` as an unsigned 32-bit `Int`.
fn crc32(data: Bytes) : Int
  examples
    crc32("123456789".bytes) == 3421780262
    crc32("".bytes) == 0
  end

  if data.size < 1024: crc32_nibble(data) else: crc32_large(data)
end

## Computes RFC 1950 Adler-32 checksum over `data` as an unsigned 32-bit `Int`.
fn adler32(data: Bytes) : Int
  examples
    adler32("Wikipedia".bytes) == 300286872
  end

  var s1 = 1
  var s2 = 0
  n = data.size
  var i = 0
  while i < n
    chunk_end = if i + 5552 < n: i + 5552 else: n
    while i + 4 <= chunk_end
      w = data.u32_be_at(i) or 0
      hi = w / 65536
      lo = w % 65536
      s1 += hi / 256
      s2 += s1
      s1 += hi % 256
      s2 += s1
      s1 += lo / 256
      s2 += s1
      s1 += lo % 256
      s2 += s1
      i += 4
    end
    while i < chunk_end
      s1 += (data.get(i) or zero_byte).to_int
      s2 += s1
      i += 1
    end
    s1 = s1 % 65521
    s2 = s2 % 65521
  end
  s2 * 65536 + s1
end

cl_order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
len_base = [
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  11,
  13,
  15,
  17,
  19,
  23,
  27,
  31,
  35,
  43,
  51,
  59,
  67,
  83,
  99,
  115,
  131,
  163,
  195,
  227,
  258
]
len_extra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
dist_base = [
  1,
  2,
  3,
  4,
  5,
  7,
  9,
  13,
  17,
  25,
  33,
  49,
  65,
  97,
  129,
  193,
  257,
  385,
  513,
  769,
  1025,
  1537,
  2049,
  3073,
  4097,
  6145,
  8193,
  12289,
  16385,
  24577
]
dist_extra = [
  0,
  0,
  0,
  0,
  1,
  1,
  2,
  2,
  3,
  3,
  4,
  4,
  5,
  5,
  6,
  6,
  7,
  7,
  8,
  8,
  9,
  9,
  10,
  10,
  11,
  11,
  12,
  12,
  13,
  13
]

struct HuffTable
  primary: List(Int)
  secondary: List(Int)
  primary_bits: Int
  primary_size: Int
end

fn make_zero_ints(count: Int) : List(Int)
  var out = []
  var i = 0
  while i < count
    out = out.append(0)
    i += 1
  end
  out
end

fn reverse_bits(code: Int, len: Int) : Int
  var c = code
  var rev = 0
  var i = 0
  while i < len
    rev = rev * 2 + (c % 2)
    c = c / 2
    i += 1
  end
  rev
end

fn build_rev8_table() : List(Int)
  var out = []
  var i = 0
  while i < 256
    out = out.append(reverse_bits(i, 8))
    i += 1
  end
  out
end

rev8_table = build_rev8_table()

fn reverse_bits_fast(code: Int, len: Int) : Int
  if len == 10
    (rev8_table.get(code % 256) or 0) * 4 + (rev8_table.get(code / 256) or 0) / 64
  else if len == 9
    (rev8_table.get(code % 256) or 0) * 2 + (code / 256)
  else if len == 8
    rev8_table.get(code) or 0
  else if len == 7
    (rev8_table.get(code) or 0) / 2
  else if len <= 8
    (rev8_table.get(code) or 0) / (pow2_table.get(8 - len) or 1)
  else
    reverse_bits(code, len)
  end
end

fn pack_litlen_entry(sym: Int, step: Int, len: Int) : Int
  if sym <= 256
    (sym * 2048 + step) * 16 + len
  else if sym <= 285
    lidx = sym - 257
    base_l = len_base.get(lidx) or 3
    extra_lb = len_extra.get(lidx) or 0
    lmask = pow2_table.get(extra_lb) or 1
    payload = (base_l * 64 + lmask) * 8 + extra_lb
    ((payload + 512) * 2048 + step) * 16 + len
  else
    0
  end
end

fn pack_dist_entry(d_sym: Int, step: Int, len: Int) : Int
  return 0 if d_sym < 0 or d_sym >= 30
  base_d = dist_base.get(d_sym) or 1
  extra_db = dist_extra.get(d_sym) or 0
  dmask = pow2_table.get(extra_db) or 1
  payload = (base_d * 16384 + dmask) * 16 + extra_db
  (payload * 1024 + step) * 16 + len
end

fn pack_huff_entry(mode: Int, sym: Int, step: Int, len: Int) : Int
  if mode == 1
    pack_litlen_entry(sym, step, len)
  else if mode == 2
    pack_dist_entry(sym, step, len)
  else
    (sym * 1024 + step) * 16 + len
  end
end

fn build_huff_table_mode(lengths: List(Int), primary_bits: Int, allow_incomplete?: Bool, mode: Int) : Result(
  HuffTable,
  Text
)
  primary_size = pow2_table.get(primary_bits) or 512
  var bl_count = make_zero_ints(16)
  var by_len = [[], [], [], [], [], [], [], [], [], [], [], [], [], [], [], []]
  var num_syms = 0
  var max_len = 0
  for (sym, len) in lengths.enumerate
    if len < 0 or len > 15
      return Error("invalid Huffman code length: #{len}")
    end
    if len > 0
      num_syms += 1
      if len > max_len
        max_len = len
      end
      prev = bl_count.get(len) or 0
      bl_count = bl_count.set(len, prev + 1) or stop "huff bl_count set"
      bucket = by_len.get(len) or []
      by_len = by_len.set(len, bucket.append(sym)) or stop "huff by_len set"
    end
  end

  if num_syms == 0
    return Ok(
      HuffTable(
        primary: make_zero_ints(primary_size),
        secondary: [],
        primary_bits: primary_bits,
        primary_size: primary_size
      )
    )
  end

  var left = 1
  var bits = 1
  while bits <= 15
    left = left * 2 - (bl_count.get(bits) or 0)
    if left < 0
      return Error("over-subscribed Huffman tree")
    end
    bits += 1
  end
  if not allow_incomplete? and left > 0 and not (num_syms == 1 and max_len == 1)
    return Error("incomplete Huffman tree")
  end

  var next_code = [0]
  var code = 0
  var b = 1
  while b <= 15
    prev_cnt = bl_count.get(b - 1) or 0
    code = (code + prev_cnt) * 2
    next_code = next_code.append(code)
    b += 1
  end

  var canon = []
  var long_entries = []
  prim_cap = if max_len < primary_bits: max_len else: primary_bits
  var l = 1
  while l <= prim_cap
    step = pow2_table.get(l) or 1
    rep = primary_size / step
    for sym in (by_len.get(l) or [])
      entry = pack_huff_entry(mode, sym, step, l)
      var r = 0
      while r < rep
        canon = canon.append(entry)
        r += 1
      end
    end
    l += 1
  end

  while l <= max_len
    var c = next_code.get(l) or 0
    slen = l - primary_bits
    shift = pow2_table.get(slen) or 1
    for sym in (by_len.get(l) or [])
      cval = c
      c += 1
      continue if (mode == 1 and sym > 285) or (mode == 2 and sym >= 30)
      long_entries = long_entries.append((cval / shift, sym, slen, cval % shift))
    end
    l += 1
  end

  var secondary = []
  var li = 0
  while li < long_entries.size
    (cur_prefix, _, _, _) = long_entries.get(li) or (0, 0, 1, 0)
    var lj = li
    var sb = 0
    while lj < long_entries.size
      (gp, _, gslen, _) = long_entries.get(lj) or (0, 0, 1, 0)
      break if gp != cur_prefix
      if gslen > sb
        sb = gslen
      end
      lj += 1
    end
    while canon.size < cur_prefix
      canon = canon.append(0)
    end
    sub_sz = pow2_table.get(sb) or 2
    var sub_canon = []
    var lk = li
    while lk < lj
      (_, lsym, lslen, lscode) = long_entries.get(lk) or (0, 0, 1, 0)
      s_step = pow2_table.get(lslen) or 1
      s_rep = sub_sz / s_step
      start_idx = lscode * s_rep
      while sub_canon.size < start_idx
        sub_canon = sub_canon.append(0)
      end
      s_entry = pack_huff_entry(mode, lsym, s_step, lslen)
      var sr = 0
      while sr < s_rep
        sub_canon = sub_canon.append(s_entry)
        sr += 1
      end
      lk += 1
    end
    while sub_canon.size < sub_sz
      sub_canon = sub_canon.append(0)
    end
    sub_off = secondary.size
    var sk = 0
    while sk < sub_sz
      secondary = secondary.append(sub_canon.get(reverse_bits_fast(sk, sb)) or 0)
      sk += 1
    end
    canon = canon.append(-(sub_off * 32 + sb))
    li = lj
  end

  while canon.size < primary_size
    canon = canon.append(0)
  end

  var primary = []
  var k = 0
  while k < primary_size
    primary = primary.append(canon.get(reverse_bits_fast(k, primary_bits)) or 0)
    k += 1
  end

  Ok(
    HuffTable(
      primary: primary,
      secondary: secondary,
      primary_bits: primary_bits,
      primary_size: primary_size
    )
  )
end

fn build_huff_table(lengths: List(Int), primary_bits: Int, allow_incomplete?: Bool) : Result(
  HuffTable,
  Text
)
  build_huff_table_mode(lengths, primary_bits, allow_incomplete?, 0)
end

struct LitLenTable
  prim: List((Byte, Int, Int))
  secondary: List(Int)
end

struct DistTable
  prim: List((Int, Int, Int, Int, Int))
  secondary: List(Int)
end

fn to_litlen_table(tbl: HuffTable) : LitLenTable
  zb = zero_byte
  bt = byte_table
  var prim = []
  for e in tbl.primary
    if e > 0 and e < 8388608
      nbits = e % 16
      q = e / 16
      prim = prim.append((bt.get(q / 2048) or zb, q % 2048, nbits))
    else
      prim = prim.append((zb, e, 0))
    end
  end
  LitLenTable(prim: prim, secondary: tbl.secondary)
end

fn to_dist_table(tbl: HuffTable) : DistTable
  var prim = []
  for e in tbl.primary
    if e > 0
      nbits = e % 16
      dq = e / 16
      step = dq % 1024
      dp = dq / 1024
      extra_db = dp % 16
      dpq = dp / 16
      dmask = dpq % 16384
      base_d = dpq / 16384
      prim = prim.append((base_d, dmask, extra_db, step, nbits))
    else
      prim = prim.append((0, 0, 0, e, 0))
    end
  end
  DistTable(prim: prim, secondary: tbl.secondary)
end

fn build_fixed_litlen() : LitLenTable
  var lens = []
  var i = 0
  while i <= 143
    lens = lens.append(8)
    i += 1
  end
  while i <= 255
    lens = lens.append(9)
    i += 1
  end
  while i <= 279
    lens = lens.append(7)
    i += 1
  end
  while i <= 287
    lens = lens.append(8)
    i += 1
  end
  case build_huff_table_mode(lens, 10, false, 1)
    Ok(t): to_litlen_table(t)
    Error(_): stop "fixed litlen table"
  end
end

fn build_fixed_dist() : DistTable
  var lens = []
  var i = 0
  while i < 32
    lens = lens.append(5)
    i += 1
  end
  case build_huff_table_mode(lens, 9, false, 2)
    Ok(t): to_dist_table(t)
    Error(_): stop "fixed dist table"
  end
end

fixed_litlen_table = build_fixed_litlen()

fixed_dist_table = build_fixed_dist()

fn read_dynamic_huff_tables(
  data: Bytes,
  pos_in: Int,
  end_pos: Int,
  bit_buf_in: Int,
  bit_cnt_in: Int
) : Result((LitLenTable, DistTable, Int, Int, Int), Text)
  zb = zero_byte
  p2 = pow2_table
  var pos = pos_in
  var bit_buf = bit_buf_in
  var bit_cnt = bit_cnt_in

  while bit_cnt < 14 and pos < end_pos
    b = (data.get(pos) or zb).to_int
    bit_buf += b * (p2.get(bit_cnt) or 1)
    bit_cnt += 8
    pos += 1
  end
  return Error("unexpected end of dynamic deflate header") if bit_cnt < 14

  hlit = (bit_buf % 32) + 257
  hdist = ((bit_buf / 32) % 32) + 1
  hclen = ((bit_buf / 1024) % 16) + 4
  bit_buf = bit_buf / 16384
  bit_cnt -= 14

  if hlit > 286 or hdist > 32
    return Error("invalid dynamic Huffman symbol count")
  end

  var cl_lens = make_zero_ints(19)
  var ci = 0
  while ci < hclen
    while bit_cnt < 3 and pos < end_pos
      b = (data.get(pos) or zb).to_int
      bit_buf += b * (p2.get(bit_cnt) or 1)
      bit_cnt += 8
      pos += 1
    end
    return Error("unexpected end of code length table") if bit_cnt < 3
    cval = bit_buf % 8
    bit_buf = bit_buf / 8
    bit_cnt -= 3
    target_idx = cl_order.get(ci) or 0
    cl_lens = cl_lens.set(target_idx, cval) or stop "cl_lens set"
    ci += 1
  end

  cl_tbl = try build_huff_table(cl_lens, 7, false)
  cl_prim = cl_tbl.primary
  total_codes = hlit + hdist
  var all_lens = []
  while all_lens.size < total_codes
    while bit_cnt < 7 and pos < end_pos
      b = (data.get(pos) or zb).to_int
      bit_buf += b * (p2.get(bit_cnt) or 1)
      bit_cnt += 8
      pos += 1
    end
    entry = cl_prim.get(bit_buf % 128) or 0
    return Error("invalid code length Huffman symbol") if entry <= 0
    nbits = entry % 16
    return Error("unexpected end of code length data") if nbits > bit_cnt
    q = entry / 16
    sym = q / 1024
    bit_buf = bit_buf / (q % 1024)
    bit_cnt -= nbits

    if sym < 16
      all_lens = all_lens.append(sym)
    else if sym == 16
      return Error("invalid repeat code 16 at start") if all_lens.empty?
      while bit_cnt < 2 and pos < end_pos
        b = (data.get(pos) or zb).to_int
        bit_buf += b * (p2.get(bit_cnt) or 1)
        bit_cnt += 8
        pos += 1
      end
      return Error("unexpected end reading repeat count") if bit_cnt < 2
      rep = 3 + (bit_buf % 4)
      bit_buf = bit_buf / 4
      bit_cnt -= 2
      return Error("code length repeat exceeds table size") if all_lens.size + rep > total_codes
      prev_len = all_lens.last or 0
      var r = 0
      while r < rep
        all_lens = all_lens.append(prev_len)
        r += 1
      end
    else if sym == 17
      while bit_cnt < 3 and pos < end_pos
        b = (data.get(pos) or zb).to_int
        bit_buf += b * (p2.get(bit_cnt) or 1)
        bit_cnt += 8
        pos += 1
      end
      return Error("unexpected end reading zero repeat 17") if bit_cnt < 3
      rep = 3 + (bit_buf % 8)
      bit_buf = bit_buf / 8
      bit_cnt -= 3
      return Error("code length zero repeat exceeds table size") if all_lens.size + rep >
        total_codes
      var r = 0
      while r < rep
        all_lens = all_lens.append(0)
        r += 1
      end
    else if sym == 18
      while bit_cnt < 7 and pos < end_pos
        b = (data.get(pos) or zb).to_int
        bit_buf += b * (p2.get(bit_cnt) or 1)
        bit_cnt += 8
        pos += 1
      end
      return Error("unexpected end reading zero repeat 18") if bit_cnt < 7
      rep = 11 + (bit_buf % 128)
      bit_buf = bit_buf / 128
      bit_cnt -= 7
      return Error("code length zero repeat exceeds table size") if all_lens.size + rep >
        total_codes
      var r = 0
      while r < rep
        all_lens = all_lens.append(0)
        r += 1
      end
    else
      return Error("invalid code length symbol: #{sym}")
    end
  end

  lit_lens = all_lens.take(hlit)
  if (lit_lens.get(256) or 0) == 0
    return Error("missing end-of-block symbol in dynamic Huffman tree")
  end
  dist_lens = all_lens.drop(hlit)
  ll_raw = try build_huff_table_mode(lit_lens, 10, true, 1)
  d_raw = try build_huff_table_mode(dist_lens, 9, true, 2)
  Ok((to_litlen_table(ll_raw), to_dist_table(d_raw), pos, bit_buf, bit_cnt))
end

fn finalize_inflate_prefix(
  done_chunks0: List(Bytes),
  hot_win: Bytes,
  pending0: List(Bytes),
  pend_len0: Int,
  lit_buf: List(Byte),
  max_output_bytes: Int
) : Bytes
  var chunks = done_chunks0
  var pending = pending0
  var pend_len = pend_len0
  if not lit_buf.empty?
    pending = pending.append(Bytes.from_list(lit_buf))
    pend_len += lit_buf.size
  end
  if not hot_win.empty?
    chunks = chunks.append(hot_win)
  end
  if pend_len > 0
    chunks = chunks.append(Bytes.join(pending))
  end
  joined = Bytes.join(chunks)
  if joined.size > max_output_bytes: joined.slice(0, max_output_bytes) else: joined
end

fn inflate_raw_from_mode(
  data: Bytes,
  start_pos: Int,
  end_pos: Int,
  max_output_bytes: Int,
  stop_at_limit?: Bool
) : Result((Bytes, Int), Text)
  return Error("invalid max_output_bytes") if max_output_bytes < 0
  if start_pos < 0 or end_pos < start_pos or end_pos > data.size
    return Error("invalid deflate bounds")
  end

  zb = zero_byte
  bt = byte_table
  p2 = pow2_table

  var pos = start_pos
  var bit_buf = 0
  var bit_cnt = 0
  var done_chunks = []
  var old_win = Bytes.empty
  var old_base = 0
  var old_end = 0
  var hot_win = Bytes.empty
  var hot_end = 0
  var pending = []
  var pend_len = 0
  var lit_buf = []
  var out_len = 0
  var is_final? = false

  while not is_final?
    while bit_cnt < 3 and pos < end_pos
      b = (data.get(pos) or zb).to_int
      bit_buf += b * (p2.get(bit_cnt) or 1)
      bit_cnt += 8
      pos += 1
    end
    return Error("unexpected end of deflate stream") if bit_cnt < 3
    bfinal = bit_buf % 2
    btype = (bit_buf / 2) % 4
    bit_buf = bit_buf / 8
    bit_cnt -= 3
    is_final? = bfinal == 1

    if btype == 0
      drop_bits = bit_cnt % 8
      bit_buf = bit_buf / (p2.get(drop_bits) or 1)
      bit_cnt -= drop_bits
      pos -= bit_cnt / 8
      bit_buf = 0
      bit_cnt = 0
      len = try read_u16_le(data, pos).or_fail("unexpected end reading stored block LEN")
      nlen = try read_u16_le(data, pos + 2).or_fail("unexpected end reading stored block NLEN")
      if len + nlen != 65535
        return Error("corrupted stored block LEN/NLEN complement")
      end
      pos += 4
      if pos + len > end_pos
        return Error("stored block exceeds input length")
      end
      if not lit_buf.empty?
        pending = pending.append(Bytes.from_list(lit_buf))
        pend_len += lit_buf.size
        out_len += lit_buf.size
        lit_buf = []
      end
      if out_len + len > max_output_bytes
        if not stop_at_limit?
          return Error("decompressed output exceeds max_output_bytes (#{max_output_bytes})")
        end
        keep = max_output_bytes - out_len
        if keep > 0
          pending = pending.append(data.slice(pos, pos + keep))
          pend_len += keep
          out_len += keep
          pos += keep
        end
        return Ok((
          finalize_inflate_prefix(
            done_chunks,
            hot_win,
            pending,
            pend_len,
            lit_buf,
            max_output_bytes
          ),
          pos
        ))
      end
      if len > 0
        pending = pending.append(data.slice(pos, pos + len))
        pend_len += len
        out_len += len
        pos += len
      end
      if hot_win.size + pend_len >= 4096
        if pend_len > 0
          blk = if pending.size == 1: (pending.first or Bytes.empty) else: Bytes.join(pending)
          hot_win = if hot_win.empty?: blk else: Bytes.join([hot_win, blk])
          hot_end += pend_len
          pending = []
          pend_len = 0
        end
        done_chunks = done_chunks.append(hot_win)
        w_keep = if old_win.size > 32768: old_win.slice(old_win.size - 32768, old_win.size) else: old_win
        old_win = if w_keep.empty?: hot_win else: Bytes.join([w_keep, hot_win])
        old_end = hot_end
        old_base = old_end - old_win.size
        hot_win = Bytes.empty
      end
    else if btype == 1 or btype == 2
      (ll_tbl, d_tbl) = if btype == 1
        (fixed_litlen_table, fixed_dist_table)
      else
        (dyn_ll, dyn_d, n_pos, n_bb, n_bc) = try read_dynamic_huff_tables(
          data,
          pos,
          end_pos,
          bit_buf,
          bit_cnt
        )
        pos = n_pos
        bit_buf = n_bb
        bit_cnt = n_bc
        (dyn_ll, dyn_d)
      end
      ll_prim = ll_tbl.prim
      ll_sec = ll_tbl.secondary
      d_prim = d_tbl.prim
      d_sec = d_tbl.secondary
      z_lit = (zb, 0, 0)
      z_dist = (0, 0, 0, 0, 0)

      while true
        if bit_cnt <= 28
          if pos + 4 <= end_pos
            w = data.u32_be_at(pos) or 0
            hi16 = w / 65536
            lo16 = w % 65536
            le32 = (hi16 / 256) +
              (hi16 % 256) * 256 +
              (lo16 / 256) * 65536 +
              (lo16 % 256) * 16777216
            bit_buf += le32 * (p2.get(bit_cnt) or 1)
            bit_cnt += 32
            pos += 4
          else
            while bit_cnt <= 52 and pos < end_pos
              b = (data.get(pos) or zb).to_int
              bit_buf += b * (p2.get(bit_cnt) or 1)
              bit_cnt += 8
              pos += 1
            end
          end
        end

        lit_limit = max_output_bytes - out_len
        var entry = 0
        var got_nonlit? = false
        while bit_cnt >= 30 and lit_buf.size + 3 <= lit_limit
          (b1, st1, n1) = ll_prim.get(bit_buf % 1024) or z_lit
          if n1 == 0
            entry = st1
            got_nonlit? = true
            break
          end
          bit_buf = bit_buf / st1
          bit_cnt -= n1
          lit_buf = lit_buf.append(b1)
          (b2, st2, n2) = ll_prim.get(bit_buf % 1024) or z_lit
          if n2 == 0
            entry = st2
            got_nonlit? = true
            break
          end
          bit_buf = bit_buf / st2
          bit_cnt -= n2
          lit_buf = lit_buf.append(b2)
          (b3, st3, n3) = ll_prim.get(bit_buf % 1024) or z_lit
          if n3 == 0
            entry = st3
            got_nonlit? = true
            break
          end
          bit_buf = bit_buf / st3
          bit_cnt -= n3
          lit_buf = lit_buf.append(b3)
        end

        if stop_at_limit? and out_len + lit_buf.size >= max_output_bytes
          return Ok((
            finalize_inflate_prefix(
              done_chunks,
              hot_win,
              pending,
              pend_len,
              lit_buf,
              max_output_bytes
            ),
            pos
          ))
        end

        if not got_nonlit?
          if bit_cnt <= 28 and pos < end_pos
            if pos + 4 <= end_pos
              w = data.u32_be_at(pos) or 0
              hi16 = w / 65536
              lo16 = w % 65536
              le32 = (hi16 / 256) +
                (hi16 % 256) * 256 +
                (lo16 / 256) * 65536 +
                (lo16 % 256) * 16777216
              bit_buf += le32 * (p2.get(bit_cnt) or 1)
              bit_cnt += 32
              pos += 4
            else
              while bit_cnt <= 52 and pos < end_pos
                b = (data.get(pos) or zb).to_int
                bit_buf += b * (p2.get(bit_cnt) or 1)
                bit_cnt += 8
                pos += 1
              end
            end
            if bit_cnt >= 30 and lit_buf.size + 3 <= lit_limit
              continue
            end
          end

          (b0, st0, n0) = ll_prim.get(bit_buf % 1024) or z_lit
          if n0 > 0
            return Error("unexpected end of deflate stream") if n0 > bit_cnt
            if out_len + lit_buf.size + 1 > max_output_bytes
              if stop_at_limit?
                return Ok((
                  finalize_inflate_prefix(
                    done_chunks,
                    hot_win,
                    pending,
                    pend_len,
                    lit_buf,
                    max_output_bytes
                  ),
                  pos
                ))
              end
              return Error("decompressed output exceeds max_output_bytes (#{max_output_bytes})")
            end
            bit_buf = bit_buf / st0
            bit_cnt -= n0
            lit_buf = lit_buf.append(b0)
            continue
          end
          entry = st0
        end

        var code_val = 0
        if entry >= 8388608
          nbits = entry % 16
          return Error("unexpected end of deflate stream") if nbits > bit_cnt
          q = entry / 16
          code_val = q / 2048
          bit_buf = bit_buf / (q % 2048)
          bit_cnt -= nbits
        else if entry < 0
          if bit_cnt < 15 and pos < end_pos
            if pos + 4 <= end_pos
              w = data.u32_be_at(pos) or 0
              hi16 = w / 65536
              lo16 = w % 65536
              le32 = (hi16 / 256) +
                (hi16 % 256) * 256 +
                (lo16 / 256) * 65536 +
                (lo16 % 256) * 16777216
              bit_buf += le32 * (p2.get(bit_cnt) or 1)
              bit_cnt += 32
              pos += 4
            else
              while bit_cnt <= 52 and pos < end_pos
                b = (data.get(pos) or zb).to_int
                bit_buf += b * (p2.get(bit_cnt) or 1)
                bit_cnt += 8
                pos += 1
              end
            end
          end
          return Error("unexpected end of deflate stream") if bit_cnt < 10
          neg = -entry
          sub_bits = neg % 32
          sub_off = neg / 32
          bit_buf2 = bit_buf / 1024
          rem_cnt = bit_cnt - 10
          sub_mask = p2.get(sub_bits) or 1
          sub_entry = ll_sec.get(sub_off + (bit_buf2 % sub_mask)) or 0
          return Error("invalid literal/length Huffman code") if sub_entry <= 0
          sub_len = sub_entry % 16
          return Error("unexpected end of deflate stream") if sub_len > rem_cnt
          sq = sub_entry / 16
          code_val = sq / 2048
          bit_buf = bit_buf2 / (sq % 2048)
          bit_cnt = rem_cnt - sub_len
        else
          return Error("invalid literal/length Huffman code")
        end

        if code_val < 256
          if out_len + lit_buf.size + 1 > max_output_bytes
            if stop_at_limit?
              return Ok((
                finalize_inflate_prefix(
                  done_chunks,
                  hot_win,
                  pending,
                  pend_len,
                  lit_buf,
                  max_output_bytes
                ),
                pos
              ))
            end
            return Error("decompressed output exceeds max_output_bytes (#{max_output_bytes})")
          end
          lit_buf = lit_buf.append(bt.get(code_val) or zb)
        else if code_val == 256
          break
        else
          lp = code_val - 512
          extra_lb = lp % 8
          lpq = lp / 8
          lmask = lpq % 64
          var copy_len = lpq / 64
          if extra_lb > 0
            if bit_cnt < extra_lb and pos < end_pos
              if pos + 4 <= end_pos
                w = data.u32_be_at(pos) or 0
                hi16 = w / 65536
                lo16 = w % 65536
                le32 = (hi16 / 256) +
                  (hi16 % 256) * 256 +
                  (lo16 / 256) * 65536 +
                  (lo16 % 256) * 16777216
                bit_buf += le32 * (p2.get(bit_cnt) or 1)
                bit_cnt += 32
                pos += 4
              else
                while bit_cnt <= 52 and pos < end_pos
                  b = (data.get(pos) or zb).to_int
                  bit_buf += b * (p2.get(bit_cnt) or 1)
                  bit_cnt += 8
                  pos += 1
                end
              end
            end
            return Error("unexpected end reading length extra bits") if bit_cnt < extra_lb
            copy_len += bit_buf % lmask
            bit_buf = bit_buf / lmask
            bit_cnt -= extra_lb
          end

          if bit_cnt <= 28
            if pos + 4 <= end_pos
              w = data.u32_be_at(pos) or 0
              hi16 = w / 65536
              lo16 = w % 65536
              le32 = (hi16 / 256) +
                (hi16 % 256) * 256 +
                (lo16 / 256) * 65536 +
                (lo16 % 256) * 16777216
              bit_buf += le32 * (p2.get(bit_cnt) or 1)
              bit_cnt += 32
              pos += 4
            else
              while bit_cnt <= 52 and pos < end_pos
                b = (data.get(pos) or zb).to_int
                bit_buf += b * (p2.get(bit_cnt) or 1)
                bit_cnt += 8
                pos += 1
              end
            end
          end

          (base_d, dmask, extra_db, d_step, d_nbits) = d_prim.get(bit_buf % 512) or z_dist
          var dist = 0
          if d_nbits > 0
            return Error("unexpected end reading distance symbol") if d_nbits > bit_cnt
            bit_buf = bit_buf / d_step
            bit_cnt -= d_nbits
            dist = base_d
            if extra_db > 0
              return Error("unexpected end reading distance extra bits") if bit_cnt < extra_db
              dist += bit_buf % dmask
              bit_buf = bit_buf / dmask
              bit_cnt -= extra_db
            end
          else if d_step < 0
            return Error("unexpected end reading distance symbol") if bit_cnt < 9
            d_neg = -d_step
            d_sub_bits = d_neg % 32
            d_sub_off = d_neg / 32
            d_buf2 = bit_buf / 512
            d_rem = bit_cnt - 9
            d_sub_mask = p2.get(d_sub_bits) or 1
            d_sub_entry = d_sec.get(d_sub_off + (d_buf2 % d_sub_mask)) or 0
            return Error("invalid distance Huffman code") if d_sub_entry <= 0
            d_sub_len = d_sub_entry % 16
            return Error("unexpected end reading distance symbol") if d_sub_len > d_rem
            dsq = d_sub_entry / 16
            dp = dsq / 1024
            bit_buf = d_buf2 / (dsq % 1024)
            bit_cnt = d_rem - d_sub_len
            s_extra_db = dp % 16
            dpq = dp / 16
            s_dmask = dpq % 16384
            dist = dpq / 16384
            if s_extra_db > 0
              return Error("unexpected end reading distance extra bits") if bit_cnt < s_extra_db
              dist += bit_buf % s_dmask
              bit_buf = bit_buf / s_dmask
              bit_cnt -= s_extra_db
            end
          else
            return Error("invalid distance Huffman code")
          end

          if not lit_buf.empty?
            pending = pending.append(Bytes.from_list(lit_buf))
            pend_len += lit_buf.size
            out_len += lit_buf.size
            lit_buf = []
          end
          if dist <= 0 or dist > out_len
            return Error("deflate distance #{dist} exceeds output size #{out_len}")
          end
          var trunc_stop? = false
          if out_len + copy_len > max_output_bytes
            if not stop_at_limit?
              return Error("decompressed output exceeds max_output_bytes (#{max_output_bytes})")
            end
            copy_len = max_output_bytes - out_len
            trunc_stop? = true
            if copy_len <= 0
              return Ok((
                finalize_inflate_prefix(
                  done_chunks,
                  hot_win,
                  pending,
                  pend_len,
                  lit_buf,
                  max_output_bytes
                ),
                pos
              ))
            end
          end
          src = out_len - dist
          if src + copy_len <= old_end
            pending = pending.append(old_win.slice(src - old_base, src - old_base + copy_len))
            pend_len += copy_len
          else if src >= old_end and src + copy_len <= hot_end
            pending = pending.append(hot_win.slice(src - old_end, src - old_end + copy_len))
            pend_len += copy_len
          else if src < old_end and src + copy_len <= hot_end
            pending = pending.append(old_win.slice(src - old_base, old_win.size))
            pending = pending.append(hot_win.slice(0, src + copy_len - old_end))
            pend_len += copy_len
          else
            if pend_len > 0
              blk = if pending.size == 1: (pending.first or Bytes.empty) else: Bytes.join(pending)
              hot_win = if hot_win.empty?: blk else: Bytes.join([hot_win, blk])
              hot_end += pend_len
              pending = []
              pend_len = 0
            end
            if dist >= copy_len
              if src >= old_end
                pending = pending.append(hot_win.slice(src - old_end, src - old_end + copy_len))
              else
                pending = pending.append(old_win.slice(src - old_base, old_win.size))
                pending = pending.append(hot_win.slice(0, src + copy_len - old_end))
              end
              pend_len += copy_len
            else
              var pat = if src >= old_end
                hot_win.slice(src - old_end, hot_win.size)
              else
                Bytes.join([old_win.slice(src - old_base, old_win.size), hot_win])
              end
              var rem = copy_len
              while rem > 0
                if pat.size >= rem
                  pending = pending.append(pat.slice(0, rem))
                  rem = 0
                else
                  pending = pending.append(pat)
                  rem -= pat.size
                  if pat.size < rem and pat.size < 256
                    pat = Bytes.join([pat, pat])
                  end
                end
              end
              pend_len += copy_len
            end
          end
          out_len += copy_len
          if trunc_stop?
            return Ok((
              finalize_inflate_prefix(
                done_chunks,
                hot_win,
                pending,
                pend_len,
                lit_buf,
                max_output_bytes
              ),
              pos
            ))
          end
          if hot_win.size + pend_len >= 4096
            if pend_len > 0
              blk = if pending.size == 1: (pending.first or Bytes.empty) else: Bytes.join(pending)
              hot_win = if hot_win.empty?: blk else: Bytes.join([hot_win, blk])
              hot_end += pend_len
              pending = []
              pend_len = 0
            end
            done_chunks = done_chunks.append(hot_win)
            w_keep = if old_win.size > 32768: old_win.slice(old_win.size - 32768, old_win.size) else: old_win
            old_win = if w_keep.empty?: hot_win else: Bytes.join([w_keep, hot_win])
            old_end = hot_end
            old_base = old_end - old_win.size
            hot_win = Bytes.empty
          end
        end
      end
    else
      return Error("reserved deflate block type 3")
    end
  end

  if not lit_buf.empty?
    pending = pending.append(Bytes.from_list(lit_buf))
    pend_len += lit_buf.size
  end
  if not hot_win.empty?
    done_chunks = done_chunks.append(hot_win)
  end
  if pend_len > 0
    done_chunks = done_chunks.append(Bytes.join(pending))
  end
  consumed_end = pos - (bit_cnt / 8)
  Ok((Bytes.join(done_chunks), consumed_end))
end

fn inflate_raw_from(data: Bytes, start_pos: Int, end_pos: Int, max_output_bytes: Int) : Result(
  (Bytes, Int),
  Text
)
  inflate_raw_from_mode(data, start_pos, end_pos, max_output_bytes, false)
end

## Decompresses a raw RFC 1951 DEFLATE stream enforcing `max_output_bytes`.
fn inflate_raw(data: Bytes, max_output_bytes: Int) : Result(Bytes, Text)
  (out, _) = try inflate_raw_from(data, 0, data.size, max_output_bytes)
  Ok(out)
end

fn read_u16_le(data: Bytes, offset: Int) : Option(Int)
  b0 = try data.get(offset)
  b1 = try data.get(offset + 1)
  Some(b0.to_int + b1.to_int * 256)
end

fn read_u32_le(data: Bytes, offset: Int) : Option(Int)
  b0 = try data.get(offset)
  b1 = try data.get(offset + 1)
  b2 = try data.get(offset + 2)
  b3 = try data.get(offset + 3)
  Some(b0.to_int + b1.to_int * 256 + b2.to_int * 65536 + b3.to_int * 16777216)
end

## Reads the trailing 4-byte little-endian ISIZE field from a gzip stream in O(1) (advisory hint only).
fn gzip_isize_hint(data: Bytes) : Option(Int)
  return None if data.size < 18
  id1 = (data.get(0) or zero_byte).to_int
  id2 = (data.get(1) or zero_byte).to_int
  cm = (data.get(2) or zero_byte).to_int
  return None if id1 != 31 or id2 != 139 or cm != 8
  read_u32_le(data, data.size - 4)
end

fn crc32_with_table(data: Bytes, crc_tbl: Option(CrcTables)) : (Int, Option(CrcTables))
  if data.size < 1024
    (crc32_nibble(data), crc_tbl)
  else
    (crc32_swar(data), Some(CrcTables(ready?: true)))
  end
end

fn parse_gzip_member_header(data: Bytes, m_start: Int, deflate_limit: Int) : Result(Int, Text)
  return Error("truncated gzip member") if m_start + 18 > data.size
  id1 = (data.get(m_start) or zero_byte).to_int
  id2 = (data.get(m_start + 1) or zero_byte).to_int
  cm = (data.get(m_start + 2) or zero_byte).to_int
  flg = (data.get(m_start + 3) or zero_byte).to_int
  if id1 != 31 or id2 != 139
    return Error("invalid gzip magic bytes")
  end
  if cm != 8
    return Error("unsupported gzip compression method: #{cm}")
  end
  if flg >= 32
    return Error("unsupported reserved gzip header flags")
  end

  fhcrc? = (flg / 2) % 2 == 1
  fextra? = (flg / 4) % 2 == 1
  fname? = (flg / 8) % 2 == 1
  fcomment? = (flg / 16) % 2 == 1

  var hdr_pos = m_start + 10

  if fextra?
    xlen = try read_u16_le(data, hdr_pos).or_fail("truncated gzip FEXTRA length")
    hdr_pos += 2 + xlen
    return Error("truncated gzip FEXTRA payload") if hdr_pos > deflate_limit
  end

  if fname?
    while hdr_pos < deflate_limit and (data.get(hdr_pos) or zero_byte).to_int != 0
      hdr_pos += 1
    end
    return Error("unterminated gzip FNAME") if hdr_pos >= deflate_limit
    hdr_pos += 1
  end

  if fcomment?
    while hdr_pos < deflate_limit and (data.get(hdr_pos) or zero_byte).to_int != 0
      hdr_pos += 1
    end
    return Error("unterminated gzip FCOMMENT") if hdr_pos >= deflate_limit
    hdr_pos += 1
  end

  if fhcrc?
    expected_hcrc = try read_u16_le(data, hdr_pos).or_fail("truncated gzip FHCRC")
    actual_hcrc = crc32(data.slice(m_start, hdr_pos)) % 65536
    if actual_hcrc != expected_hcrc
      return Error("gzip header CRC-16 mismatch")
    end
    hdr_pos += 2
    return Error("truncated gzip header") if hdr_pos > deflate_limit
  end

  Ok(hdr_pos)
end

## Decompresses an RFC 1952 `gzip` stream (including header flags, concatenated members, CRC-32 & ISIZE).
fn decompress_gzip_with_crc_table(data: Bytes, max_output_bytes: Int, crc_tbl: Option(CrcTables)) : Result(
  (Bytes, Option(CrcTables)),
  Text
)
  return Error("invalid max_output_bytes") if max_output_bytes < 0
  return Error("gzip input too short") if data.size < 18

  var members = []
  var total_out = 0
  var m_start = 0
  var cur_tbl = crc_tbl

  while m_start < data.size
    deflate_limit = data.size - 8
    hdr_pos = try parse_gzip_member_header(data, m_start, deflate_limit)

    budget = max_output_bytes - total_out
    (member_bytes, consumed_end) = try inflate_raw_from(data, hdr_pos, deflate_limit, budget)
    return Error("truncated gzip trailer") if consumed_end + 8 > data.size

    expected_crc = try read_u32_le(data, consumed_end).or_fail("truncated gzip CRC-32")
    expected_isize = try read_u32_le(data, consumed_end + 4).or_fail("truncated gzip ISIZE")
    (actual_crc, next_tbl) = crc32_with_table(member_bytes, cur_tbl)
    cur_tbl = next_tbl
    if actual_crc != expected_crc
      return Error("gzip CRC-32 mismatch (expected #{expected_crc}, got #{actual_crc})")
    end
    actual_isize = member_bytes.size % 4294967296
    if actual_isize != expected_isize
      return Error("gzip ISIZE mismatch (expected #{expected_isize}, got #{actual_isize})")
    end

    total_out += member_bytes.size
    members = members.append(member_bytes)
    m_start = consumed_end + 8
  end

  Ok((Bytes.join(members), cur_tbl))
end

## Decompresses at most `prefix_bytes` from a gzip stream and reports `(prefix_bytes_out, full_isize)`.
fn decompress_gzip_prefix(data: Bytes, prefix_bytes: Int) : Result((Bytes, Int), Text)
  return Error("invalid prefix_bytes") if prefix_bytes < 0
  return Error("gzip input too short") if data.size < 18
  deflate_limit = data.size - 8
  hdr_pos = try parse_gzip_member_header(data, 0, deflate_limit)
  isize = read_u32_le(data, data.size - 4) or 0
  (out, _) = try inflate_raw_from_mode(data, hdr_pos, deflate_limit, prefix_bytes, true)
  full_len = if isize > out.size: isize else: out.size
  Ok((out, full_len))
end

## Decompresses an RFC 1952 `gzip` stream (including header flags, concatenated members, CRC-32 & ISIZE).
fn decompress_gzip(data: Bytes, max_output_bytes: Int) : Result(Bytes, Text)
  (out, _) = try decompress_gzip_with_crc_table(data, max_output_bytes, None)
  Ok(out)
end

fn valid_zlib_header?(data: Bytes) : Bool
  return false if data.size < 6
  cmf = (data.get(0) or zero_byte).to_int
  flg = (data.get(1) or zero_byte).to_int
  cm = cmf % 16
  cinfo = cmf / 16
  fdict = (flg / 32) % 2
  cm == 8 and cinfo <= 7 and fdict == 0 and (cmf * 256 + flg) % 31 == 0
end

## Decompresses an RFC 1950 `zlib` stream and validates its Adler-32 trailer.
fn decompress_zlib(data: Bytes, max_output_bytes: Int) : Result(Bytes, Text)
  return Error("invalid max_output_bytes") if max_output_bytes < 0
  return Error("zlib input too short") if data.size < 6
  cmf = (data.get(0) or zero_byte).to_int
  flg = (data.get(1) or zero_byte).to_int
  cm = cmf % 16
  cinfo = cmf / 16
  fdict = (flg / 32) % 2
  if cm != 8 or cinfo > 7
    return Error("invalid zlib compression method/window")
  end
  if (cmf * 256 + flg) % 31 != 0
    return Error("invalid zlib header check")
  end
  if fdict != 0
    return Error("unsupported zlib preset dictionary (FDICT)")
  end
  (out, consumed_end) = try inflate_raw_from(data, 2, data.size - 4, max_output_bytes)
  expected_adler = try data.u32_be_at(consumed_end).or_fail("truncated zlib Adler-32 trailer")
  actual_adler = adler32(out)
  if actual_adler != expected_adler
    return Error("zlib Adler-32 mismatch (expected #{expected_adler}, got #{actual_adler})")
  end
  Ok(out)
end

## Decompresses HTTP `Content-Encoding: deflate` (zlib-wrapped with raw-DEFLATE fallback).
fn decompress_deflate(data: Bytes, max_output_bytes: Int) : Result(Bytes, Text)
  if valid_zlib_header?(data)
    case decompress_zlib(data, max_output_bytes)
      Ok(out): Ok(out)
      Error(msg):
        if msg.contains?("max_output_bytes")
          Error(msg)
        else
          inflate_raw(data, max_output_bytes)
        end
    end
  else
    inflate_raw(data, max_output_bytes)
  end
end

## Decompresses an HTTP response `body` according to its `Content-Encoding` header value, optionally reusing `crc_tbl`.
fn decompress_http_with_crc_table(
  encoding: Option(Text),
  body: Bytes,
  max_output_bytes: Int,
  crc_tbl: Option(CrcTables)
) : Result((Bytes, Option(CrcTables)), Text)
  raw_enc = case encoding
    None: return Ok((body, crc_tbl))
    Some(s): s.trim
  end
  return Ok((body, crc_tbl)) if raw_enc.empty? or body.empty?

  codings = raw_enc.split(",").map(fn(t) t.trim.ascii_lowercase end).filter(fn(t) not t.empty? end)
    .reverse
  var cur = body
  var cur_tbl = crc_tbl
  for enc in codings
    if enc == "identity"
      Unit
    else if enc == "gzip" or enc == "x-gzip"
      (next_cur, next_tbl) = try decompress_gzip_with_crc_table(cur, max_output_bytes, cur_tbl)
      cur = next_cur
      cur_tbl = next_tbl
    else if enc == "deflate"
      cur = try decompress_deflate(cur, max_output_bytes)
    else
      return Error("unsupported Content-Encoding: #{enc}")
    end
  end
  Ok((cur, cur_tbl))
end

## Decompresses an HTTP response `body` according to its `Content-Encoding` header value.
fn decompress_http(encoding: Option(Text), body: Bytes, max_output_bytes: Int) : Result(Bytes, Text)
  (out, _) = try decompress_http_with_crc_table(encoding, body, max_output_bytes, None)
  Ok(out)
end

test "deflate stored, fixed Huffman, dynamic Huffman with RLE overlap, and error checks"
  # Stored block: "Stored block OK"
  stored_bytes = Bytes.from_hex("010f00f0ff53746f72656420626c6f636b204f4b") or stop "stored hex"
  assert inflate_raw(stored_bytes, default_max_output_bytes) == Ok("Stored block OK".bytes)

  # Fixed Huffman block
  fixed_bytes = Bytes.from_hex(
    "f348cdc9c95748cbac484d51f0284d4bcb4dcc5354f0c0266868646c626a666e610900"
  ) or
    stop "fixed hex"
  assert inflate_raw(fixed_bytes, default_max_output_bytes) ==
    Ok("Hello fixed Huffman! Hello fixed Huffman! 123456789".bytes)

  # Dynamic Huffman block with RLE overlap ('A' * 300) + repeated phrase
  dyn_bytes = Bytes.from_hex(
    "73741c05c482908c5485c2d2cce46c85a4a2fcf23c85b4fc0a85acd2dc826285fcb2d4228512a0744e6255a5424a7eba9ec2a8e251c5a38a471593aad8352f451100"
  ) or
    stop "dyn hex"
  assert inflate_raw(dyn_bytes, default_max_output_bytes) is Ok(dyn_out)
  assert dyn_out.size == 1429
  assert (dyn_out.decode_utf8 or "").starts_with?("AAAAAAAAAA")
  assert (dyn_out.decode_utf8 or "").ends_with?("End!")

  # Corrupted stored complement fails cleanly
  bad_stored = Bytes.from_hex("010f00000053746f72656420626c6f636b204f4b") or stop "bad"
  assert inflate_raw(bad_stored, default_max_output_bytes) is Error(_)

  # CRC-32 across 0..10 byte inputs exercises both 4-byte fast path and tail path
  assert crc32("".bytes) == 0
  assert crc32("a".bytes) == 3904355907
  assert crc32("ab".bytes) == 2659403885
  assert crc32("abc".bytes) == 891568578
  assert crc32("abcd".bytes) == 3984772369
  assert crc32("abcde".bytes) == 2240272485
  assert crc32("abcdef".bytes) == 1267612143
  assert crc32("abcdefg".bytes) == 824863398
  assert crc32("abcdefgh".bytes) == 2934909520
  assert crc32("abcdefghi".bytes) == 2376698031
  assert crc32("123456789".bytes) == 3421780262
  assert crc32("1234567890".bytes) == 639479525
end

test "gzip header flags, concatenated members, zlib, raw deflate fallback, CRC/ISIZE/Adler, and bomb guard"
  # Gzip with FEXTRA + FNAME + FCOMMENT + FHCRC
  gz_flags = Bytes.from_hex(
    "1f8b081e000000000003060041420200cafe68656c6c6f2e747874007465737420636f6d6d656e7400e9cef3cd772aca2f2f4e5570afca2c5070cb494c2f56f0f7560400e01afd1317000000"
  ) or
    stop "gz_flags hex"
  assert decompress_gzip(gz_flags, default_max_output_bytes) == Ok("MoBrowse Gzip Flags OK!".bytes)

  # Concatenated two-member gzip stream
  gz_concat = Bytes.from_hex(
    "1f8b0800000000000003f34dcd4d4a2d32d4050076b3a381080000001f8b0800000000000003f34dcd4d4a2d325204009eac38a308000000"
  ) or
    stop "gz_concat hex"
  assert decompress_http(Some("gzip"), gz_concat, default_max_output_bytes) ==
    Ok("Member1-Member2!".bytes)

  # Corrupted gzip CRC-32 fails
  bad_crc_gz = Bytes.from_hex("1f8b0800000000000003f34dcd4d4a2d32d4050076b3a38008000000") or
    stop "bad_crc"
  assert decompress_gzip(bad_crc_gz, default_max_output_bytes) is Error(_)

  # Corrupted gzip ISIZE fails
  bad_isize_gz = Bytes.from_hex("1f8b0800000000000003f34dcd4d4a2d32d4050076b3a38109000000") or
    stop "bad_isize"
  assert decompress_gzip(bad_isize_gz, default_max_output_bytes) is Error(_)

  # Zlib stream + corrupted Adler-32 check
  zlib_bytes = Bytes.from_hex("78da8bcac94c522848acccc94f4cb152a8a8ac323432a63f09000c7a2d0a") or
    stop "zlib hex"
  assert decompress_http(Some("deflate"), zlib_bytes, default_max_output_bytes) is Ok(z_out)
  assert (z_out.decode_utf8 or "").starts_with?("Zlib payload: xyz123")
  bad_adler = Bytes.from_hex("78da8bcac94c522848acccc94f4cb152a8a8ac323432a63f09000c7a2d0b") or
    stop "bad_adler"
  assert decompress_zlib(bad_adler, default_max_output_bytes) is Error(_)

  # Raw DEFLATE fallback via Content-Encoding: deflate
  fixed_raw = Bytes.from_hex(
    "f348cdc9c95748cbac484d51f0284d4bcb4dcc5354f0c0266868646c626a666e610900"
  ) or
    stop "fixed_raw"
  assert decompress_http(Some("deflate"), fixed_raw, default_max_output_bytes) ==
    Ok("Hello fixed Huffman! Hello fixed Huffman! 123456789".bytes)

  # Gzip bomb guard fails cleanly against max_output_bytes
  gz_bomb = Bytes.from_hex(
    "1f8b0800000000000203edc13101000000c2a0f54f6d0d0fa000000000000000000000000000000000000000783002532f97204e0000"
  ) or
    stop "gz_bomb"
  assert gzip_isize_hint(gz_bomb) == Some(20000)
  assert decompress_gzip(gz_bomb, 4096) is Error(bomb_err)
  assert bomb_err.contains?("max_output_bytes")
  assert decompress_gzip(gz_bomb, 32768) is Ok(bomb_ok)
  assert bomb_ok.size == 20000
  assert decompress_gzip_prefix(gz_bomb, 4096) is Ok((pref_out, pref_total))
  assert pref_out == bomb_ok.slice(0, 4096) and pref_total == 20000

  # Verify Slice-by-24 SWAR CRC-32 across boundary sizes (0..24KiB+) matches nibble path
  tbl = build_crc_tables()
  for sz in [0, 1, 9, 15, 16, 17, 23, 24, 25, 31, 32, 47, 48, 1024, 2000]
    bs = "MoBrowse-SWAR16-Check!".bytes
    var acc = "".bytes
    while acc.size < sz
      acc = Bytes.join([acc, bs])
    end
    sample = acc.slice(0, sz)
    assert crc32_swar_with_tables(sample, tbl) == crc32_nibble(sample)
    assert crc32(sample) == crc32_nibble(sample)
  end

  var big_chunk = "MoBrowse-v0.2-CRC32-Payload!"
  var rep = 0
  while rep < 10
    big_chunk = "#{big_chunk}#{big_chunk}"
    rep += 1
  end
  big_bytes = big_chunk.bytes
  assert big_bytes.size >= 24576
  assert crc32(big_bytes) == crc32_nibble(big_bytes)
  assert crc32_large("123456789".bytes) == 3421780262
end
