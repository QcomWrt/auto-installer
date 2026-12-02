# ==============================================================================
# lib/27_install_ui_progress.sh
# Tampilan progres install dan pesan selesai.
# Langkah install yang memanggil fungsi di bagian ini: (tidak dipanggil langsung; dipakai fungsi lain)
# Fungsi: show_install_banner, show_install_progress, install_display_start, install_display_finish, install_display_on_exit, show_install_finished, open_menu_after_install
# File ini hanya berisi definisi fungsi. Di-source oleh setup-autoscript-compat.sh.
# ==============================================================================

show_install_banner() {
  cat <<'EOF'
=========================================
AutoScript QPROJECT Nexus sedang di install
harap tunggu :)
=========================================
EOF
}

show_install_progress() {
  local pct="$1"
  local msg="$2"
  local width filled empty
  local bar_filled bar_empty

  width=40
  filled=$((pct * width / 100))
  empty=$((width - filled))
  bar_filled="$(printf '%*s' "${filled}" '' | tr ' ' '=')"
  bar_empty="$(printf '%*s' "${empty}" '' | tr ' ' '-')"

  printf '[%s%s] %3d%% | %s\n' "${bar_filled}" "${bar_empty}" "${pct}" "${msg}"
  iui_anim_update "${pct}" "${msg}"
}

install_display_start() {
  local log_file="/var/lib/sc-qproject/install.log"
  INSTALL_LOG_START_BYTES="$(wc -c < "${log_file}" 2>/dev/null | tr -cd '0-9' || true)"
  INSTALL_LOG_START_BYTES="${INSTALL_LOG_START_BYTES:-0}"
  if iui_anim_supported && iui_anim_start "${log_file}"; then
    # Trap dipasang sebelum apa pun bisa gagal: tanpa itu, install yang gagal
    # hanya meninggalkan layar animasi yang berhenti tanpa penjelasan.
    trap install_display_on_exit EXIT
    exec >>"${log_file}" 2>&1
  fi
  show_install_banner
}

install_display_finish() {
  if [[ -n "${IUI_ANIM_PID}" ]]; then
    # Beri waktu bar mencapai 100% sebelum layar diganti ringkasan akhir.
    sleep 0.6 2>/dev/null || true
    iui_anim_stop
    trap - EXIT
  fi
  return 0
}

install_display_on_exit() {
  local rc="$?"
  trap - EXIT
  iui_anim_abort "${rc}" || true
  exit "${rc}"
}

show_install_finished() {
  local log_file="/var/lib/sc-qproject/install.log"
  iui_collect_finish_facts
  # Peringatan yang tercatat sejak install ini dimulai (bukan dari percobaan lama).
  IUI_WARNINGS="$(tail -c "+$(( ${INSTALL_LOG_START_BYTES:-0} + 1 ))" "${log_file}" 2>/dev/null | grep -c 'PERINGATAN\|Peringatan' || true)"
  if [[ ! "${IUI_WARNINGS}" =~ ^[0-9]+$ ]]; then IUI_WARNINGS=0; fi
  if [[ "${SC_ORIG_STDOUT_IS_TTY:-0}" == "1" ]] && iui_tty_ok; then
    # Keluaran sebelumnya lewat tee; beri jeda supaya tidak menyusul layar ini.
    sleep 0.3 2>/dev/null || true
    iui_init auto
    { printf '\033[H\033[2J'; iui_screen_finished "${API_AUTH_TOKEN}"; } >/dev/tty
    if [[ "${INSTALL_LOG_DISABLE:-0}" != "1" ]]; then
      iui_init none
      IUI_COLS=80 iui_screen_finished "$(mask_secret "${API_AUTH_TOKEN}")" >> "${log_file}" 2>/dev/null || true
      iui_init auto
    fi
  else
    iui_init none
    IUI_COLS=80 iui_screen_finished "${API_AUTH_TOKEN}"
  fi
  return 0
}

open_menu_after_install() {
  # Pakai status tty ASLI yang direkam sebelum stdout dialihkan ke `tee` di
  # awal main() (exec > >(tee ...) membuat -t 1 selalu gagal walau sesi
  # aslinya interaktif, mis. di dalam `screen -S qproject-sc ...`). Tanpa ini,
  # menu tidak pernah kebuka otomatis dan screen langsung terminate begitu
  # main() selesai (user cuma lihat "[screen is terminating]").
  local stdin_tty="${SC_ORIG_STDIN_IS_TTY:-}" stdout_tty="${SC_ORIG_STDOUT_IS_TTY:-}" enter_key=""
  [[ -z "${stdin_tty}" ]] && { [[ -t 0 ]] && stdin_tty=1 || stdin_tty=0; }
  [[ -z "${stdout_tty}" ]] && { [[ -t 1 ]] && stdout_tty=1 || stdout_tty=0; }
  if [[ -x /usr/local/sbin/menu-sc-qproject && "${stdin_tty}" == "1" && "${stdout_tty}" == "1" ]]; then
    # Menu langsung membersihkan layar, jadi ringkasan install ditahan dulu
    # sampai pengguna selesai membacanya (dan menyalin token API).
    if iui_tty_ok; then
      printf '\n  %sTekan Enter untuk membuka menu SC QPROJECT...%s ' "${IUI_VAL}${IUI_BOLD}" "${IUI_NC}" >/dev/tty
      IFS= read -r enter_key </dev/tty || true
    fi
    /usr/local/sbin/menu-sc-qproject </dev/tty >/dev/tty 2>&1 || true
  else
    echo
    echo "Install selesai. Jalankan perintah: menu"
  fi
}
