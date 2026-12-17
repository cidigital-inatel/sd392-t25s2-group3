// ============================================================================
// Projeto: Acelerador ML-KEM com Interface AXI4 (Entregável M1.2)
// Arquivo: mlkem_keccak_tb.sv
// Descrição: Testbench original em SystemVerilog para verificação funcional
//            completa do Motor Keccak (mlkem_keccak_engine), com modelo de
//            referência comportamental (Golden Model), rastreabilidade direta
//            ao padrão NIST FIPS 203 e telemetria precisa de ciclos de clock.
// Referências Normativas:
//   - NIST FIPS 203 (Module-Lattice-Based Key-Encapsulation Mechanism):
//       §3.3 (Destruição de valores intermediários / Zeroização)
//       §4.1 (Funções Criptográficas: H, G, J, PRF, XOF)
//       §4.2.2 (Algoritmo 7 SampleNTT e Algoritmo 8 SamplePolyCBD)
//       §5.1 / §6.1 / §6.2 / §6.3 / §7.2 / §7.3 / §8 (Tabela 2)
//   - NIST FIPS 202 (SHA-3 Standard: Permutation-Based Hash and XOF):
//       §3.2 (Permutação Keccak-f[1600]: Theta, Rho, Pi, Chi, Iota)
//       §4 / §6.1 / §6.2 (Esponja e sufixos de domínio SHA3 / SHAKE)
// ============================================================================

`timescale 1ns/1ps

module mlkem_keccak_tb;

  // --------------------------------------------------------------------------
  // Importação do pacote de tipos, constantes e funções auxiliares do DUT
  // --------------------------------------------------------------------------
  import mlkem_keccak_pkg::*;

  // --------------------------------------------------------------------------
  // Parâmetros de Temporização, Largura de Barramento e Limites de Segurança
  // --------------------------------------------------------------------------
  localparam int CLK_PERIOD_NS   = 10;   // Período do clock: 10 ns (100 MHz)
  localparam int DATA_WIDTH      = 64;   // Largura do barramento de dados (64 bits)
  localparam int DATA_BYTES      = DATA_WIDTH / 8;
  localparam int MAX_MSG_BYTES   = 512;  // Capacidade máxima de entrada nos vetores
  localparam int MAX_OUT_BYTES   = 512;  // Capacidade máxima de saída nos vetores
  localparam int TIMEOUT_CYCLES  = 2000; // Limite de ciclos para evitar travamento

  // --------------------------------------------------------------------------
  // Sinais de Interconexão com o DUT (Design Under Test)
  // --------------------------------------------------------------------------
  logic                  clk_i;
  logic                  rst_ni;

  // Interface de comando e controle criptográfico
  logic                  start_i;
  keccak_mode_e          mode_i;
  keccak_cmd_e           cmd_i;
  logic                  zeroize_i;

  // Interface de entrada de dados (Sponge Absorb)
  logic [DATA_WIDTH-1:0] data_in_i;
  logic                  data_in_valid_i;
  logic                  data_in_ready_o;
  logic                  data_in_last_i;
  logic [2:0]            data_in_bytes_i;

  // Interface de saída de dados (Sponge Squeeze / Digest)
  logic [DATA_WIDTH-1:0] data_out_o;
  logic                  data_out_valid_o;
  logic                  data_out_ready_i;
  logic                  data_out_last_o;

  // Sinais de estado e telemetria
  logic                  ready_o;
  logic                  busy_o;
  logic                  done_o;
  logic                  error_o;

  // --------------------------------------------------------------------------
  // Contadores Globais de Tempo (Ciclos de Clock) e Placar de Verificação
  // --------------------------------------------------------------------------
  int unsigned cycle_cnt = 0; // Contador monotônico de bordas de subida de clk_i
  int          total_tests = 0;
  int          pass_tests  = 0;
  int          fail_tests  = 0;

  // --------------------------------------------------------------------------
  // Instanciação do DUT (mlkem_keccak_engine)
  // --------------------------------------------------------------------------
  mlkem_keccak_engine #(
    .DATA_WIDTH(DATA_WIDTH)
  ) u_dut (
    .clk_i            (clk_i),
    .rst_ni           (rst_ni),
    .start_i          (start_i),
    .mode_i           (mode_i),
    .cmd_i            (cmd_i),
    .zeroize_i        (zeroize_i),
    .data_in_i        (data_in_i),
    .data_in_valid_i  (data_in_valid_i),
    .data_in_ready_o  (data_in_ready_o),
    .data_in_last_i   (data_in_last_i),
    .data_in_bytes_i  (data_in_bytes_i),
    .data_out_o       (data_out_o),
    .data_out_valid_o (data_out_valid_o),
    .data_out_ready_i (data_out_ready_i),
    .data_out_last_o  (data_out_last_o),
    .ready_o          (ready_o),
    .busy_o           (busy_o),
    .done_o           (done_o),
    .error_o          (error_o)
  );

  // --------------------------------------------------------------------------
  // Gerador de Clock e Contador de Ciclos (100 MHz, borda de subida = +1 ciclo)
  // --------------------------------------------------------------------------
  initial begin
    clk_i = 1'b0;
    forever #(CLK_PERIOD_NS / 2) clk_i = ~clk_i;
  end

  always @(posedge clk_i) begin
    cycle_cnt <= cycle_cnt + 1;
  end

  // ==========================================================================
  // MODELO DE REFERÊNCIA COMPORTAMENTAL (GOLDEN MODEL - FIPS 202 / FIPS 203)
  // ==========================================================================
  // Implementa a permutação Keccak-f[1600] e a construção esponja em software
  // de verificação (SystemVerilog) de forma independente dos submódulos RTL,
  // permitindo validar qualquer vetor de entrada e comprimento arbitrário.
  // --------------------------------------------------------------------------

  // Função auxiliar: aplica uma rodada completa R = ι ∘ χ ∘ π ∘ ρ ∘ θ
  function automatic logic [1599:0] ref_keccak_round(
    input logic [1599:0] st_in,
    input int unsigned   round_idx
  );
    logic [63:0] a [0:4][0:4];
    logic [63:0] b [0:4][0:4];
    logic [63:0] c [0:4];
    logic [63:0] d [0:4];
    logic [1599:0] st_out;
    begin
      // Desempacota o estado de 1600 bits na matriz 5x5 de lanes de 64 bits
      for (int x = 0; x < 5; x++) begin
        for (int y = 0; y < 5; y++) begin
          a[x][y] = st_in[64 * (x + 5 * y) +: 64];
        end
      end

      // 1) Etapa Theta: paridade de colunas e difusão linear
      for (int x = 0; x < 5; x++) begin
        c[x] = a[x][0] ^ a[x][1] ^ a[x][2] ^ a[x][3] ^ a[x][4];
      end
      for (int x = 0; x < 5; x++) begin
        d[x] = c[(x + 4) % 5] ^ keccak_rotl64(c[(x + 1) % 5], 1);
        for (int y = 0; y < 5; y++) begin
          a[x][y] = a[x][y] ^ d[x];
        end
      end

      // 2) Etapas Rho + Pi combinadas: rotação intra-lane e permutação espacial
      for (int x = 0; x < 5; x++) begin
        for (int y = 0; y < 5; y++) begin
          b[y][(2 * x + 3 * y) % 5] = keccak_rotl64(a[x][y], keccak_rho_offset(x, y));
        end
      end

      // 3) Etapa Chi: mistura não linear linha a linha
      for (int x = 0; x < 5; x++) begin
        for (int y = 0; y < 5; y++) begin
          a[x][y] = b[x][y] ^ ((~b[(x + 1) % 5][y]) & b[(x + 2) % 5][y]);
        end
      end

      // 4) Etapa Iota: injeção da constante de rodada RC[round_idx] em A[0,0]
      a[0][0] = a[0][0] ^ keccak_round_constant(round_idx[4:0]);

      // Reempacota a matriz 5x5 no vetor plano de 1600 bits
      st_out = '0;
      for (int x = 0; x < 5; x++) begin
        for (int y = 0; y < 5; y++) begin
          st_out[64 * (x + 5 * y) +: 64] = a[x][y];
        end
      end
      return st_out;
    end
  endfunction : ref_keccak_round

  // Função auxiliar: executa todas as 24 rodadas de Keccak-f[1600]
  function automatic logic [1599:0] ref_keccak_f1600(
    input logic [1599:0] st_in
  );
    logic [1599:0] st_cur;
    begin
      st_cur = st_in;
      for (int unsigned r = 0; r < KECCAK_ROUNDS; r++) begin
        st_cur = ref_keccak_round(st_cur, r);
      end
      return st_cur;
    end
  endfunction : ref_keccak_f1600

  // Task de referência: calcula o digest/XOF esperado para qualquer modo Keccak
  task automatic ref_keccak_sponge(
    input  keccak_mode_e mode_sel,
    input  byte unsigned msg_in [0:MAX_MSG_BYTES-1],
    input  int           msg_len,
    input  int           out_len,
    output byte unsigned out_buf [0:MAX_OUT_BYTES-1]
  );
    logic [1599:0] st;
    int            rate_bytes;
    byte unsigned  domain_byte;
    int            pos;
    int            out_idx;
    begin
      st = 1600'h0;
      for (int i = 0; i < MAX_OUT_BYTES; i++) out_buf[i] = 8'h00;

      // Seleção de taxa (rate) e sufixo de domínio conforme FIPS 202 / FIPS 203 §4.1
      unique case (mode_sel)
        MODE_SHA3_256: begin rate_bytes = 136; domain_byte = 8'h06; end
        MODE_SHA3_512: begin rate_bytes = 72;  domain_byte = 8'h06; end
        MODE_SHAKE128: begin rate_bytes = 168; domain_byte = 8'h1F; end
        MODE_SHAKE256: begin rate_bytes = 136; domain_byte = 8'h1F; end
        default:       begin rate_bytes = 136; domain_byte = 8'h06; end
      endcase

      // Fase de Absorção (Absorb)
      pos = 0;
      for (int i = 0; i < msg_len; i++) begin
        st[8 * pos +: 8] = st[8 * pos +: 8] ^ msg_in[i];
        pos++;
        if (pos == rate_bytes) begin
          st  = ref_keccak_f1600(st);
          pos = 0;
        end
      end

      // Aplicação do padding pad10*1 com separação de domínio
      st[8 * pos +: 8] = st[8 * pos +: 8] ^ domain_byte;
      st[8 * (rate_bytes - 1) +: 8] = st[8 * (rate_bytes - 1) +: 8] ^ 8'h80;
      st = ref_keccak_f1600(st);

      // Fase de Extração (Squeeze)
      out_idx = 0;
      while (out_idx < out_len) begin
        for (int b = 0; (b < rate_bytes) && (out_idx < out_len); b++) begin
          out_buf[out_idx] = st[8 * b +: 8];
          out_idx++;
        end
        if (out_idx < out_len) begin
          st = ref_keccak_f1600(st);
        end
      end
    end
  endtask : ref_keccak_sponge

  // ==========================================================================
  // ROTINAS DE ESTÍMULO, SINCRONIZAÇÃO E TELEMETRIA DO TESTBENCH
  // ==========================================================================

  // Aplica reset assíncrono ativo em nível baixo e inicializa sinais de entrada
  task automatic apply_reset();
    rst_ni           = 1'b0;
    start_i          = 1'b0;
    mode_i           = MODE_SHA3_256;
    cmd_i            = CMD_INIT;
    zeroize_i        = 1'b0;
    data_in_i        = '0;
    data_in_valid_i  = 1'b0;
    data_in_last_i   = 1'b0;
    data_in_bytes_i  = 3'd0;
    data_out_ready_i = 1'b1;

    repeat (3) @(posedge clk_i);
    @(negedge clk_i);
    rst_ni = 1'b1;
    @(posedge clk_i);
    $display("[INFO | Ciclo %04d | %0t | posedge clk_i] Reset liberado. ready_o=%0b busy_o=%0b error_o=%0b",
             cycle_cnt, $time, ready_o, busy_o, error_o);
  endtask : apply_reset

  // Envia um pulso de comando síncrono de 1 ciclo na borda de subida de clk_i
  task automatic issue_cmd(
    input keccak_mode_e mode_sel,
    input keccak_cmd_e  cmd_sel
  );
    @(posedge clk_i);
    mode_i  <= mode_sel;
    cmd_i   <= cmd_sel;
    start_i <= 1'b1;
    @(posedge clk_i);
    start_i <= 1'b0;
  endtask : issue_cmd

  // Aguarda até que done_o == 1 (com proteção de timeout em ciclos)
  task automatic wait_done(
    input  string ctx_label,
    output bit    timed_out
  );
    int waited;
    begin
      timed_out = 1'b0;
      waited    = 0;
      while (!done_o && (waited < TIMEOUT_CYCLES)) begin
        @(posedge clk_i);
        waited++;
      end
      if (!done_o) begin
        timed_out = 1'b1;
        $display("  [TIMEOUT | Ciclo %04d | %0t | posedge clk_i] %s excedeu %0d ciclos aguardando done_o!",
                 cycle_cnt, $time, ctx_label, TIMEOUT_CYCLES);
      end
    end
  endtask : wait_done

  // Aguarda até que ready_o == 1 (com proteção de timeout em ciclos)
  task automatic wait_ready(
    input  string ctx_label,
    output bit    timed_out
  );
    int waited;
    begin
      timed_out = 1'b0;
      waited    = 0;
      while (!ready_o && (waited < TIMEOUT_CYCLES)) begin
        @(posedge clk_i);
        waited++;
      end
      if (!ready_o) begin
        timed_out = 1'b1;
        $display("  [TIMEOUT | Ciclo %04d | %0t | posedge clk_i] %s excedeu %0d ciclos aguardando ready_o!",
                 cycle_cnt, $time, ctx_label, TIMEOUT_CYCLES);
      end
    end
  endtask : wait_ready

  // Transfere um vetor de bytes completo (0 a MAX_MSG_BYTES) pela interface Absorb
  task automatic absorb_bytes(
    input keccak_mode_e mode_sel,
    input byte unsigned msg_buf [0:MAX_MSG_BYTES-1],
    input int           msg_len
  );
    int            offset;
    int            chunk;
    logic [63:0]   word_val;
    logic          is_last;
    logic [2:0]    enc_bytes;
    int            waited;
    begin
      if (msg_len == 0) begin
        // Mensagem vazia: nenhum dado absorvido antes de CMD_FINISH
        return;
      end

      issue_cmd(mode_sel, CMD_ABSORB);

      offset = 0;
      while (offset < msg_len) begin
        chunk = ((msg_len - offset) >= DATA_BYTES) ? DATA_BYTES : (msg_len - offset);
        word_val = 64'h0;
        for (int b = 0; b < chunk; b++) begin
          word_val[8 * b +: 8] = msg_buf[offset + b];
        end
        is_last   = ((offset + chunk) >= msg_len);
        // Na interface do DUT, 3'd0 codifica palavra cheia de 8 bytes
        enc_bytes = (chunk == 8) ? 3'd0 : chunk[2:0];

        // Aguarda data_in_ready_o == 1 antes de efetivar a transferência
        waited = 0;
        @(posedge clk_i);
        while (!data_in_ready_o && (waited < TIMEOUT_CYCLES)) begin
          @(posedge clk_i);
          waited++;
        end

        data_in_i       <= word_val;
        data_in_valid_i <= 1'b1;
        data_in_last_i  <= is_last;
        data_in_bytes_i <= enc_bytes;

        @(posedge clk_i);
        data_in_valid_i <= 1'b0;
        data_in_last_i  <= 1'b0;

        offset += chunk;
      end
    end
  endtask : absorb_bytes

  // Extrai out_len bytes da interface Squeeze, com suporte opcional a contrapressão
  task automatic squeeze_bytes(
    input  keccak_mode_e mode_sel,
    input  int           out_len,
    input  bit           use_backpressure,
    output byte unsigned dut_buf [0:MAX_OUT_BYTES-1],
    output bit           saw_last_early,
    output bit           saw_last_at_end,
    output bit           timed_out
  );
    int collected;
    int cycle_bp;
    int waited;
    begin
      for (int i = 0; i < MAX_OUT_BYTES; i++) dut_buf[i] = 8'h00;
      saw_last_early  = 1'b0;
      saw_last_at_end = 1'b0;
      timed_out       = 1'b0;

      issue_cmd(mode_sel, CMD_SQUEEZE);

      collected = 0;
      cycle_bp  = 0;
      waited    = 0;

      while ((collected < out_len) && (waited < TIMEOUT_CYCLES)) begin
        // Aplica contrapressão periódica se habilitada (ready=0 a cada 3 ciclos)
        if (use_backpressure && ((cycle_bp % 3) == 1)) begin
          data_out_ready_i <= 1'b0;
        end else begin
          data_out_ready_i <= 1'b1;
        end

        @(posedge clk_i);
        cycle_bp++;
        waited++;

        if (data_out_valid_o && data_out_ready_i) begin
          for (int b = 0; (b < DATA_BYTES) && (collected < out_len); b++) begin
            dut_buf[collected] = data_out_o[8 * b +: 8];
            collected++;
          end
          if (data_out_last_o) begin
            if (collected < out_len) saw_last_early  = 1'b1;
            else                     saw_last_at_end = 1'b1;
          end
        end
      end

      data_out_ready_i <= 1'b1;
      if (collected < out_len) begin
        timed_out = 1'b1;
      end
    end
  endtask : squeeze_bytes

  // Imprime um resumo hexadecimal conciso (até 8 bytes iniciais e finais)
  function automatic string fmt_hex_preview(
    input byte unsigned buf_in [0:MAX_OUT_BYTES-1],
    input int           len_bytes
  );
    string s;
    begin
      s = "";
      if (len_bytes <= 16) begin
        for (int i = 0; i < len_bytes; i++) begin
          s = {s, $sformatf("%02x", buf_in[i])};
        end
      end else begin
        for (int i = 0; i < 8; i++) begin
          s = {s, $sformatf("%02x", buf_in[i])};
        end
        s = {s, "..."};
        for (int i = len_bytes - 8; i < len_bytes; i++) begin
          s = {s, $sformatf("%02x", buf_in[i])};
        end
      end
      return s;
    end
  endfunction : fmt_hex_preview

  // Registra e imprime o resultado padronizado de cada caso de teste
  task automatic report_case(
    input string case_id,
    input string fips_ref,
    input int    start_cyc,
    input int    end_cyc,
    input bit    passed,
    input string detail
  );
    int lat;
    begin
      total_tests++;
      lat = end_cyc - start_cyc;
      if (passed) begin
        pass_tests++;
        $display("[PASS] %-14s | %-28s | Ciclos: %04d->%04d (%3d cyc, posedge clk_i) | %s",
                 case_id, fips_ref, start_cyc, end_cyc, lat, detail);
      end else begin
        fail_tests++;
        $display("[FAIL] %-14s | %-28s | Ciclos: %04d->%04d (%3d cyc, posedge clk_i) | %s",
                 case_id, fips_ref, start_cyc, end_cyc, lat, detail);
      end
    end
  endtask : report_case

  // Executa fluxo completo: INIT -> ABSORB -> FINISH -> SQUEEZE e compara com Golden Model
  task automatic run_keccak_kat_case(
    input string        case_id,
    input string        fips_ref,
    input keccak_mode_e mode_sel,
    input byte unsigned msg_buf [0:MAX_MSG_BYTES-1],
    input int           msg_len,
    input int           out_len,
    input bit           use_backpressure,
    input bit           expect_last_flag,
    input bit           check_known_hex,
    input string        known_preview_hex
  );
    byte unsigned ref_out [0:MAX_OUT_BYTES-1];
    byte unsigned dut_out [0:MAX_OUT_BYTES-1];
    int           cyc_start;
    int           cyc_end;
    int           mismatch_idx;
    bit           tmo;
    bit           last_early;
    bit           last_end;
    bit           ok;
    string        dut_hex;
    string        ref_hex;
    string        detail_str;
    begin
      // Calcula saída esperada no Golden Model antes de estimular o DUT
      ref_keccak_sponge(mode_sel, msg_buf, msg_len, out_len, ref_out);

      // Aguarda DUT ocioso antes de iniciar medição de latência do caso
      wait_ready(case_id, tmo);
      cyc_start = cycle_cnt;

      // 1. Inicializa o contexto Keccak (equivalente a XOF.Init / reset de esponja)
      issue_cmd(mode_sel, CMD_INIT);
      wait_done({case_id, " INIT"}, tmo);
      wait_ready({case_id, " POST-INIT"}, tmo);

      // 2. Absorve a mensagem de entrada (se msg_len > 0)
      absorb_bytes(mode_sel, msg_buf, msg_len);
      if (msg_len > 0) begin
        wait_ready({case_id, " POST-ABSORB"}, tmo);
      end

      // 3. Aplica padding de domínio e permuta bloco final
      issue_cmd(mode_sel, CMD_FINISH);
      wait_done({case_id, " FINISH"}, tmo);
      wait_ready({case_id, " POST-FINISH"}, tmo);

      // 4. Extrai os bytes de saída (Digest ou XOF)
      squeeze_bytes(mode_sel, out_len, use_backpressure, dut_out, last_early, last_end, tmo);

      // Se modo SHAKE excedeu o limite sem encerrar (ex.: SHAKE256 192B), purga estado
      if (expect_last_flag) begin
        wait_ready({case_id, " POST-SQUEEZE"}, tmo);
      end else begin
        @(posedge clk_i);
        zeroize_i <= 1'b1;
        @(posedge clk_i);
        zeroize_i <= 1'b0;
        wait_ready({case_id, " ZEROIZE-END"}, tmo);
      end

      cyc_end = cycle_cnt;

      // Comparação byte a byte entre DUT e Golden Model
      mismatch_idx = -1;
      for (int i = 0; i < out_len; i++) begin
        if (dut_out[i] !== ref_out[i]) begin
          mismatch_idx = i;
          break;
        end
      end

      dut_hex = fmt_hex_preview(dut_out, out_len);
      ref_hex = fmt_hex_preview(ref_out, out_len);

      ok = (!tmo) && (!error_o) && (mismatch_idx == -1) && (!last_early);
      if (expect_last_flag && !last_end) begin
        ok = 1'b0;
      end
      if (check_known_hex && (dut_hex != known_preview_hex)) begin
        ok = 1'b0;
      end

      if (ok) begin
        detail_str = $sformatf("in=%0dB out=%0dB | digest=%s", msg_len, out_len, dut_hex);
      end else begin
        detail_str = $sformatf("in=%0dB out=%0dB mismatch@%0d | dut=%s ref=%s tmo=%0b err=%0b last_end=%0b",
                               msg_len, out_len, mismatch_idx, dut_hex, ref_hex, tmo, error_o, last_end);
      end

      report_case(case_id, fips_ref, cyc_start, cyc_end, ok, detail_str);
    end
  endtask : run_keccak_kat_case

  // ==========================================================================
  // CASOS DE TESTE RASTREÁVEIS AO PADRÃO NIST FIPS 203
  // ==========================================================================

  // Teste 1: Verificação de Reset, CMD_INIT e Sinais de Controle (IDLE/READY/DONE)
  task automatic run_test_init_and_ctrl();
    int cyc_start;
    int cyc_end;
    bit tmo;
    bit ok;
    begin
      cyc_start = cycle_cnt;
      issue_cmd(MODE_SHA3_256, CMD_INIT);
      wait_done("T1_INIT", tmo);
      @(posedge clk_i); // Aguarda retorno para ST_IDLE (ready_o=1, busy_o=0)
      cyc_end = cycle_cnt;

      ok = (!tmo) && (ready_o === 1'b1) && (busy_o === 1'b0) && (error_o === 1'b0);
      report_case("T1_INIT_CTRL", "FIPS 203 Sec.4.1 Init", cyc_start, cyc_end, ok,
                  $sformatf("ready_o=%0b busy_o=%0b error_o=%0b", ready_o, busy_o, error_o));
    end
  endtask : run_test_init_and_ctrl

  // Teste 2: Função H(s) := SHA3-256(s) (FIPS 203 §4.1 eq. 4.4 / §6.1 / §7.3)
  task automatic run_test_sha3_256_H();
    byte unsigned msg [0:MAX_MSG_BYTES-1];
    begin
      // 2a: Mensagem vazia (KAT oficial NIST FIPS 202 / 203)
      for (int i = 0; i < MAX_MSG_BYTES; i++) msg[i] = 8'h00;
      run_keccak_kat_case(
        "T2a_H_EMPTY", "FIPS 203 Sec.4.1 H(\"\")",
        MODE_SHA3_256, msg, 0, 32, 1'b0, 1'b1,
        1'b1, "a7ffc6f8bf1ed766...82d80a4b80f8434a"
      );

      // 2b: Entrada de 32 bytes (ex.: hash de semente/chave de 256 bits)
      for (int i = 0; i < 32; i++) msg[i] = byte'(8'hA0 + i);
      run_keccak_kat_case(
        "T2b_H_32B", "FIPS 203 Sec.6.1 H(ek_32B)",
        MODE_SHA3_256, msg, 32, 32, 1'b0, 1'b1,
        1'b0, ""
      );

      // 2c: Entrada multi-bloco (147 bytes > rate 136B) com palavra final parcial (3B)
      for (int i = 0; i < 147; i++) msg[i] = byte'((i * 7 + 3) & 8'hFF);
      run_keccak_kat_case(
        "T2c_H_MULTIBLK", "FIPS 203 Sec.7.3 H(ek_multi)",
        MODE_SHA3_256, msg, 147, 32, 1'b1, 1'b1,
        1'b0, ""
      );
    end
  endtask : run_test_sha3_256_H

  // Teste 3: Função G(c) := SHA3-512(c) (FIPS 203 §4.1 eq. 4.5 / §5.1 / §6.2)
  task automatic run_test_sha3_512_G();
    byte unsigned msg [0:MAX_MSG_BYTES-1];
    begin
      // 3a: Mensagem vazia (KAT oficial NIST FIPS 202 / 203)
      for (int i = 0; i < MAX_MSG_BYTES; i++) msg[i] = 8'h00;
      run_keccak_kat_case(
        "T3a_G_EMPTY", "FIPS 203 Sec.4.1 G(\"\")",
        MODE_SHA3_512, msg, 0, 64, 1'b0, 1'b1,
        1'b1, "a69f73cca23a9ac5...01758586281dcd26"
      );

      // 3b: Expansão de semente G(d || k) com k=3 (ML-KEM-768, 33 bytes, Alg. 13 linha 1)
      for (int i = 0; i < 32; i++) msg[i] = byte'(8'h10 + i);
      msg[32] = 8'h03; // Separação de domínio k=3 (FIPS 203 §5.1 nota de rodapé 1)
      run_keccak_kat_case(
        "T3b_G_DK_33B", "FIPS 203 Alg.13 G(d||k)",
        MODE_SHA3_512, msg, 33, 64, 1'b0, 1'b1,
        1'b0, ""
      );

      // 3c: Entrada multi-bloco (80 bytes > rate 72B de SHA3-512) com contrapressão
      for (int i = 0; i < 80; i++) msg[i] = byte'(8'hFF - i);
      run_keccak_kat_case(
        "T3c_G_MULTIBLK", "FIPS 203 Alg.17 G(m||H)",
        MODE_SHA3_512, msg, 80, 64, 1'b1, 1'b1,
        1'b0, ""
      );
    end
  endtask : run_test_sha3_512_G

  // Teste 4: Função XOF := SHAKE128 (FIPS 203 §4.1 Alg. 2 / §4.2.2 Alg. 7 SampleNTT)
  task automatic run_test_shake128_XOF();
    byte unsigned msg [0:MAX_MSG_BYTES-1];
    begin
      // 4a: Mensagem vazia (KAT oficial NIST FIPS 202, primeiros 32 bytes)
      for (int i = 0; i < MAX_MSG_BYTES; i++) msg[i] = 8'h00;
      run_keccak_kat_case(
        "T4a_XOF_EMPTY", "FIPS 203 Sec.4.1 XOF(\"\")",
        MODE_SHAKE128, msg, 0, 32, 1'b0, 1'b0,
        1'b1, "7f9c2ba4e88f827d...eb1a6eacfa66ef26"
      );

      // 4b: Entrada de 34 bytes (rho || j || i) para SampleNTT, extraindo 168B (1 bloco rate)
      for (int i = 0; i < 32; i++) msg[i] = byte'(8'h55 ^ i);
      msg[32] = 8'h01; // índice j
      msg[33] = 8'h02; // índice i
      run_keccak_kat_case(
        "T4b_XOF_34B", "FIPS 203 Alg.7 SampleNTT",
        MODE_SHAKE128, msg, 34, 168, 1'b0, 1'b1,
        1'b0, ""
      );

      // 4c: Entrada multi-bloco (176 bytes > rate 168B) com contrapressão na saída
      for (int i = 0; i < 176; i++) msg[i] = byte'((i * 11) & 8'hFF);
      run_keccak_kat_case(
        "T4c_XOF_MULTI", "FIPS 203 Sec.4.1 XOF_multi",
        MODE_SHAKE128, msg, 176, 168, 1'b1, 1'b1,
        1'b0, ""
      );
    end
  endtask : run_test_shake128_XOF

  // Teste 5: Funções PRF_eta(s,b) e J(s) := SHAKE256 (FIPS 203 §4.1 eq. 4.3/4.4, Alg. 8/18)
  task automatic run_test_shake256_PRF_J();
    byte unsigned msg [0:MAX_MSG_BYTES-1];
    begin
      // 5a: Mensagem vazia (KAT oficial NIST FIPS 202, 64 bytes)
      for (int i = 0; i < MAX_MSG_BYTES; i++) msg[i] = 8'h00;
      run_keccak_kat_case(
        "T5a_J_EMPTY", "FIPS 203 Sec.4.1 SHAKE256(\"\")",
        MODE_SHAKE256, msg, 0, 64, 1'b0, 1'b0,
        1'b1, "46b9dd2b0ba88d13...40292eacb3b7c4be"
      );

      // 5b: PRF_3(sigma, N) com entrada 33B e saída de 192B (eta=3 -> Squeeze multi-bloco!)
      for (int i = 0; i < 32; i++) msg[i] = byte'(8'hC0 + i);
      msg[32] = 8'h05; // nonce N
      run_keccak_kat_case(
        "T5b_PRF3_192B", "FIPS 203 Sec.4.1 PRF_3(s,b)",
        MODE_SHAKE256, msg, 33, 192, 1'b1, 1'b0,
        1'b0, ""
      );

      // 5c: Função J(z || c) com entrada multi-bloco (150 bytes) e saída de 32B
      for (int i = 0; i < 150; i++) msg[i] = byte'((i * 5 + 1) & 8'hFF);
      run_keccak_kat_case(
        "T5c_J_150B", "FIPS 203 Alg.18 J(z||c)",
        MODE_SHAKE256, msg, 150, 32, 1'b0, 1'b0,
        1'b0, ""
      );
    end
  endtask : run_test_shake256_PRF_J

  // Teste 6: Zeroização de Segurança (FIPS 203 §3.3) e Fila de Comando Pendente
  task automatic run_test_zeroize_and_queue();
    byte unsigned msg [0:MAX_MSG_BYTES-1];
    byte unsigned ref_empty [0:MAX_OUT_BYTES-1];
    byte unsigned dut_empty [0:MAX_OUT_BYTES-1];
    int           cyc_start;
    int           cyc_end;
    bit           tmo;
    bit           last_early;
    bit           last_end;
    bit           ok;
    bit           saw_err_overflow;
    begin
      // 6a: Zeroização durante permutação em andamento (FIPS 203 §3.3)
      wait_ready("T6a_PRE", tmo);
      cyc_start = cycle_cnt;

      issue_cmd(MODE_SHA3_256, CMD_INIT);
      wait_done("T6a_INIT", tmo);
      wait_ready("T6a_POST_INIT", tmo);

      for (int i = 0; i < 16; i++) msg[i] = byte'(8'hDE);
      absorb_bytes(MODE_SHA3_256, msg, 16);
      wait_ready("T6a_POST_ABS", tmo);

      // Dispara FINISH para entrar em ST_PERMUTE e aciona zeroize_i após 5 ciclos
      issue_cmd(MODE_SHA3_256, CMD_FINISH);
      repeat (5) @(posedge clk_i);
      zeroize_i <= 1'b1;
      @(posedge clk_i);
      zeroize_i <= 1'b0;
      wait_ready("T6a_POST_ZERO", tmo);

      // Verifica que após zeroização o estado está limpo (FINISH+SQUEEZE equivale a "")
      for (int i = 0; i < MAX_MSG_BYTES; i++) msg[i] = 8'h00;
      ref_keccak_sponge(MODE_SHA3_256, msg, 0, 32, ref_empty);

      issue_cmd(MODE_SHA3_256, CMD_FINISH);
      wait_done("T6a_CLEAN_FIN", tmo);
      wait_ready("T6a_CLEAN_RDY", tmo);
      squeeze_bytes(MODE_SHA3_256, 32, 1'b0, dut_empty, last_early, last_end, tmo);
      wait_ready("T6a_END", tmo);
      cyc_end = cycle_cnt;

      ok = (!tmo) && (!error_o) && last_end;
      for (int i = 0; i < 32; i++) begin
        if (dut_empty[i] !== ref_empty[i]) ok = 1'b0;
      end
      report_case("T6a_ZEROIZE", "FIPS 203 Sec.3.3 Zeroize", cyc_start, cyc_end, ok,
                  $sformatf("estado_limpo=%0b digest=%s", ok, fmt_hex_preview(dut_empty, 32)));

      // 6b: Teste da fila de 1 comando pendente e detecção de overflow (error_o)
      wait_ready("T6b_PRE", tmo);
      cyc_start = cycle_cnt;
      issue_cmd(MODE_SHA3_256, CMD_FINISH); // Entra em ST_PERMUTE (24 ciclos)
      repeat (2) @(posedge clk_i);
      // 1o comando pendente (deve ser aceito na fila sem erro)
      issue_cmd(MODE_SHA3_256, CMD_INIT);
      // 2o comando pendente enquanto fila já está cheia (deve sinalizar error_o=1)
      @(posedge clk_i);
      mode_i  <= MODE_SHA3_256;
      cmd_i   <= CMD_INIT;
      start_i <= 1'b1;
      #1; // Amostra sinal combinacional error_o antes da borda seguinte
      saw_err_overflow = error_o;
      @(posedge clk_i);
      start_i <= 1'b0;

      wait_ready("T6b_END", tmo);
      cyc_end = cycle_cnt;

      ok = (!tmo) && saw_err_overflow;
      report_case("T6b_CMD_QUEUE", "Controle Fila Pendente", cyc_start, cyc_end, ok,
                  $sformatf("overflow_error_o=%0b ready_o=%0b", saw_err_overflow, ready_o));
    end
  endtask : run_test_zeroize_and_queue

  // ==========================================================================
  // SEQUÊNCIA PRINCIPAL DE EXECUÇÃO DA SIMULAÇÃO
  // ==========================================================================
  initial begin
    $timeformat(-9, 1, " ns", 8);
    $display("====================================================================================");
    $display(" INICIO DA SIMULACAO: mlkem_keccak_engine (Rastreavel a NIST FIPS 203 / FIPS 202)");
    $display(" Clock: %0d MHz (Periodo = %0d ns) | Barramento: %0d bits",
             1000 / CLK_PERIOD_NS, CLK_PERIOD_NS, DATA_WIDTH);
    $display("====================================================================================");

    apply_reset();

    run_test_init_and_ctrl();
    run_test_sha3_256_H();
    run_test_sha3_512_G();
    run_test_shake128_XOF();
    run_test_shake256_PRF_J();
    run_test_zeroize_and_queue();

    $display("====================================================================================");
    $display(" RESUMO FINAL: %0d/%0d testes passaram | Falhas: %0d | Ciclos totais: %0d (%0t)",
             pass_tests, total_tests, fail_tests, cycle_cnt, $time);
    if (fail_tests == 0) begin
      $display(" STATUS GERAL: [PASS] Todas as primitivas Keccak FIPS 203 validadas!");
    end else begin
      $display(" STATUS GERAL: [FAIL] Existem falhas na verificacao!");
    end
    $display("====================================================================================");

    $finish;
  end

endmodule : mlkem_keccak_tb
