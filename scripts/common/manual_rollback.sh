#!/bin/bash

# Common manual rollback entrypoint for actionable codes.
# Output contract:
#   line1: ACTION_STATUS (롤백완료|조치실패)
#   line2: ACTION_DETAIL

CODE="${1:-}"
BACKUP_DIR="${2:-}"

fail() {
  printf "%s\n%s\n" "조치실패" "$1"
  exit 0
}

done_ok() {
  printf "%s\n%s\n" "롤백완료" "$1"
  exit 0
}

meta_get() {
  local key="$1"
  local file="$2"
  grep "^${key}=" "$file" 2>/dev/null | head -1 | cut -d= -f2-
}

to_bool() {
  local v
  v="$(echo "${1:-}" | tr '[:upper:]' '[:lower:]')"
  [[ "$v" == "true" || "$v" == "1" || "$v" == "yes" ]]
}

require_file() {
  local path="$1"
  [[ -f "$path" ]] || fail "백업 파일 없음: ${path}"
}

require_dir() {
  local path="$1"
  [[ -d "$path" ]] || fail "백업 디렉토리 없음: ${path}"
}

restore_owner_perm_file() {
  local target="$1"
  local meta="$2"
  local owner perm

  require_file "$meta"
  owner="$(meta_get OWNER "$meta")"
  perm="$(meta_get PERM "$meta")"
  [[ -n "$owner" && -n "$perm" ]] || fail "메타 데이터 손상: ${meta}"

  chown "${owner}:root" "$target" 2>/dev/null
  chmod "$perm" "$target" 2>/dev/null
}

[[ -n "$CODE" ]] || fail "롤백 코드가 지정되지 않음"
[[ -n "$BACKUP_DIR" ]] || fail "백업 디렉토리가 지정되지 않음"
require_dir "$BACKUP_DIR"

case "$CODE" in
  U-01)
    require_file "${BACKUP_DIR}/sshd_config.bak"
    cp -p "${BACKUP_DIR}/sshd_config.bak" /etc/ssh/sshd_config 2>/dev/null
    rm -f "${BACKUP_DIR}/sshd_config.bak" 2>/dev/null
    done_ok "수동 롤백 완료: /etc/ssh/sshd_config 복원"
    ;;

  U-03)
    require_file "${BACKUP_DIR}/faillock.meta"
    require_file "${BACKUP_DIR}/faillock_conf.bak"

    if to_bool "$(meta_get AUTHSELECT_ENABLED "${BACKUP_DIR}/faillock.meta")"; then
      if command -v authselect >/dev/null 2>&1; then
        authselect disable-feature with-faillock 2>/dev/null || \
          authselect disable-feature with-faillock --force 2>/dev/null || true
      fi
    fi

    for pf in system-auth password-auth; do
      if [[ -f "${BACKUP_DIR}/${pf}.bak" ]]; then
        cp -p "${BACKUP_DIR}/${pf}.bak" "/etc/pam.d/${pf}" 2>/dev/null
      fi
    done

    if grep -q "FILE_NOT_EXISTED" "${BACKUP_DIR}/faillock_conf.bak" 2>/dev/null; then
      rm -f /etc/security/faillock.conf 2>/dev/null
    else
      cp -p "${BACKUP_DIR}/faillock_conf.bak" /etc/security/faillock.conf 2>/dev/null
    fi

    rm -f \
      "${BACKUP_DIR}/faillock_conf.bak" \
      "${BACKUP_DIR}/system-auth.bak" \
      "${BACKUP_DIR}/password-auth.bak" \
      "${BACKUP_DIR}/faillock.meta" 2>/dev/null
    done_ok "수동 롤백 완료: faillock/PAM 설정 복원"
    ;;

  U-04)
    require_file "${BACKUP_DIR}/etc_passwd.bak"
    cp -p "${BACKUP_DIR}/etc_passwd.bak" /etc/passwd 2>/dev/null
    [[ -f "${BACKUP_DIR}/etc_shadow.bak" ]] && cp -p "${BACKUP_DIR}/etc_shadow.bak" /etc/shadow 2>/dev/null
    rm -f "${BACKUP_DIR}/etc_passwd.bak" "${BACKUP_DIR}/etc_shadow.bak" 2>/dev/null
    done_ok "수동 롤백 완료: passwd/shadow 복원"
    ;;

  U-12)
    require_file "${BACKUP_DIR}/etc_profile.bak"
    cp -p "${BACKUP_DIR}/etc_profile.bak" /etc/profile 2>/dev/null
    rm -f "${BACKUP_DIR}/etc_profile.bak" 2>/dev/null
    done_ok "수동 롤백 완료: /etc/profile 복원"
    ;;

  U-13)
    require_file "${BACKUP_DIR}/u13_encrypt.meta"
    require_file "${BACKUP_DIR}/login_defs.bak"
    cp -p "${BACKUP_DIR}/login_defs.bak" /etc/login.defs 2>/dev/null

    while IFS='|' read -r type orig bak; do
      [[ "$type" != "PAM" ]] && continue
      [[ -f "$bak" ]] && cp -p "$bak" "$orig" 2>/dev/null
    done < "${BACKUP_DIR}/u13_encrypt.meta"

    rm -f "${BACKUP_DIR}/login_defs.bak" 2>/dev/null
    while IFS='|' read -r type _ bak; do
      [[ "$type" != "PAM" ]] && continue
      [[ -n "$bak" ]] && rm -f "$bak" 2>/dev/null
    done < "${BACKUP_DIR}/u13_encrypt.meta"
    rm -f "${BACKUP_DIR}/u13_encrypt.meta" 2>/dev/null
    done_ok "수동 롤백 완료: 암호화 정책 설정 복원"
    ;;

  U-16)
    restore_owner_perm_file "/etc/passwd" "${BACKUP_DIR}/etc_passwd.meta"
    rm -f "${BACKUP_DIR}/etc_passwd.meta" 2>/dev/null
    done_ok "수동 롤백 완료: /etc/passwd 권한 복원"
    ;;

  U-18)
    restore_owner_perm_file "/etc/shadow" "${BACKUP_DIR}/etc_shadow.meta"
    rm -f "${BACKUP_DIR}/etc_shadow.meta" 2>/dev/null
    done_ok "수동 롤백 완료: /etc/shadow 권한 복원"
    ;;

  U-19)
    restore_owner_perm_file "/etc/hosts" "${BACKUP_DIR}/etc_hosts.meta"
    rm -f "${BACKUP_DIR}/etc_hosts.meta" 2>/dev/null
    done_ok "수동 롤백 완료: /etc/hosts 권한 복원"
    ;;

  U-21)
    require_file "${BACKUP_DIR}/syslog_conf.meta"
    while IFS='|' read -r file orig_owner orig_perm; do
      [[ -z "$file" ]] && continue
      chown "$orig_owner" "$file" 2>/dev/null
      chmod "$orig_perm" "$file" 2>/dev/null
    done < "${BACKUP_DIR}/syslog_conf.meta"
    rm -f "${BACKUP_DIR}/syslog_conf.meta" 2>/dev/null
    done_ok "수동 롤백 완료: syslog 파일 권한 복원"
    ;;

  U-22)
    restore_owner_perm_file "/etc/services" "${BACKUP_DIR}/etc_services.meta"
    rm -f "${BACKUP_DIR}/etc_services.meta" 2>/dev/null
    done_ok "수동 롤백 완료: /etc/services 권한 복원"
    ;;

  U-30)
    require_file "${BACKUP_DIR}/etc_profile_umask.bak"
    cp -p "${BACKUP_DIR}/etc_profile_umask.bak" /etc/profile 2>/dev/null
    rm -f "${BACKUP_DIR}/etc_profile_umask.bak" 2>/dev/null
    done_ok "수동 롤백 완료: /etc/profile UMASK 복원"
    ;;

  U-34)
    require_file "${BACKUP_DIR}/finger_service.meta"
    if command -v systemctl >/dev/null 2>&1; then
      IFS=',' read -ra masked <<< "$(meta_get MASKED_SERVICES "${BACKUP_DIR}/finger_service.meta")"
      for svc in "${masked[@]}"; do
        [[ -n "$svc" ]] && systemctl unmask "$svc" 2>/dev/null
      done

      IFS=',' read -ra prev_enabled <<< "$(meta_get ENABLED_SERVICES "${BACKUP_DIR}/finger_service.meta")"
      for svc in "${prev_enabled[@]}"; do
        [[ -n "$svc" ]] && systemctl enable "$svc" 2>/dev/null
      done

      IFS=',' read -ra prev_running <<< "$(meta_get RUNNING_SERVICES "${BACKUP_DIR}/finger_service.meta")"
      for svc in "${prev_running[@]}"; do
        [[ -n "$svc" ]] && systemctl start "$svc" 2>/dev/null
      done
    fi

    xinetd_path="$(meta_get XINETD_FINGER "${BACKUP_DIR}/finger_service.meta")"
    if [[ -n "$xinetd_path" && -f "${BACKUP_DIR}/xinetd_finger.bak" ]]; then
      cp -p "${BACKUP_DIR}/xinetd_finger.bak" "$xinetd_path" 2>/dev/null
      if command -v systemctl >/dev/null 2>&1; then
        systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null || true
      fi
    fi

    rm -f "${BACKUP_DIR}/finger_service.meta" "${BACKUP_DIR}/xinetd_finger.bak" 2>/dev/null
    done_ok "수동 롤백 완료: Finger 서비스 설정 복원"
    ;;

  U-41)
    require_file "${BACKUP_DIR}/autofs_service.meta"
    svc="$(meta_get SERVICE "${BACKUP_DIR}/autofs_service.meta")"
    [[ -n "$svc" ]] || fail "메타 데이터 손상: SERVICE 누락"
    svc_name="${svc%.service}"

    if command -v systemctl >/dev/null 2>&1; then
      if to_bool "$(meta_get WAS_MASKED "${BACKUP_DIR}/autofs_service.meta")"; then
        systemctl unmask "${svc_name}.service" 2>/dev/null || true
      fi
      if to_bool "$(meta_get WAS_ENABLED "${BACKUP_DIR}/autofs_service.meta")"; then
        systemctl enable "${svc_name}.service" 2>/dev/null || true
      fi
      if to_bool "$(meta_get WAS_RUNNING "${BACKUP_DIR}/autofs_service.meta")"; then
        systemctl start "${svc_name}.service" 2>/dev/null || true
      fi
    fi

    rm -f "${BACKUP_DIR}/autofs_service.meta" 2>/dev/null
    done_ok "수동 롤백 완료: autofs 서비스 상태 복원"
    ;;

  U-43)
    require_file "${BACKUP_DIR}/nis_service.meta"
    if command -v systemctl >/dev/null 2>&1; then
      IFS=',' read -ra masked <<< "$(meta_get MASKED_SERVICES "${BACKUP_DIR}/nis_service.meta")"
      for svc in "${masked[@]}"; do
        [[ -n "$svc" ]] && systemctl unmask "$svc" 2>/dev/null
      done

      IFS=',' read -ra prev_enabled <<< "$(meta_get ENABLED_SERVICES "${BACKUP_DIR}/nis_service.meta")"
      for svc in "${prev_enabled[@]}"; do
        [[ -n "$svc" ]] && systemctl enable "$svc" 2>/dev/null
      done

      IFS=',' read -ra prev_running <<< "$(meta_get RUNNING_SERVICES "${BACKUP_DIR}/nis_service.meta")"
      for svc in "${prev_running[@]}"; do
        [[ -n "$svc" ]] && systemctl start "$svc" 2>/dev/null
      done
    fi

    [[ -f "${BACKUP_DIR}/defaultdomain.bak" ]] && cp -p "${BACKUP_DIR}/defaultdomain.bak" /etc/defaultdomain 2>/dev/null
    rm -f "${BACKUP_DIR}/nis_service.meta" "${BACKUP_DIR}/defaultdomain.bak" 2>/dev/null
    done_ok "수동 롤백 완료: NIS 서비스 설정 복원"
    ;;

  U-44)
    require_file "${BACKUP_DIR}/tftp_talk_service.meta"
    if command -v systemctl >/dev/null 2>&1; then
      IFS=',' read -ra masked <<< "$(meta_get MASKED_SERVICES "${BACKUP_DIR}/tftp_talk_service.meta")"
      for svc in "${masked[@]}"; do
        [[ -n "$svc" ]] && systemctl unmask "$svc" 2>/dev/null
      done

      IFS=',' read -ra prev_enabled <<< "$(meta_get ENABLED_SERVICES "${BACKUP_DIR}/tftp_talk_service.meta")"
      for svc in "${prev_enabled[@]}"; do
        [[ -n "$svc" ]] && systemctl enable "$svc" 2>/dev/null
      done

      IFS=',' read -ra prev_running <<< "$(meta_get RUNNING_SERVICES "${BACKUP_DIR}/tftp_talk_service.meta")"
      for svc in "${prev_running[@]}"; do
        [[ -n "$svc" ]] && systemctl start "$svc" 2>/dev/null
      done
    fi

    xinetd_restored=false
    IFS=',' read -ra xinetd_files <<< "$(meta_get XINETD_ACTIVE "${BACKUP_DIR}/tftp_talk_service.meta")"
    for f in "${xinetd_files[@]}"; do
      [[ -z "$f" ]] && continue
      fname="$(basename "$f")"
      if [[ -f "${BACKUP_DIR}/xinetd_${fname}.bak" ]]; then
        cp -p "${BACKUP_DIR}/xinetd_${fname}.bak" "$f" 2>/dev/null
        xinetd_restored=true
      fi
      rm -f "${BACKUP_DIR}/xinetd_${fname}.bak" 2>/dev/null
    done
    if [[ "$xinetd_restored" == true ]] && command -v systemctl >/dev/null 2>&1; then
      systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null || true
    fi

    rm -f "${BACKUP_DIR}/tftp_talk_service.meta" 2>/dev/null
    done_ok "수동 롤백 완료: tftp/talk/ntalk 설정 복원"
    ;;

  U-52)
    require_file "${BACKUP_DIR}/telnet_service.meta"

    masked_line="$(grep '^MASKED|' "${BACKUP_DIR}/telnet_service.meta" 2>/dev/null | head -1 | cut -d'|' -f2-)"
    if command -v systemctl >/dev/null 2>&1; then
      IFS=',' read -ra masked <<< "$masked_line"
      for svc in "${masked[@]}"; do
        [[ -n "$svc" ]] && systemctl unmask "$svc" 2>/dev/null
      done
    fi

    xinetd_restored=false
    while IFS='|' read -r type info; do
      [[ -z "$type" ]] && continue
      case "$type" in
        SYSTEMD)
          svc="${info%%:*}"
          state="${info#*:}"
          if command -v systemctl >/dev/null 2>&1; then
            [[ "$state" == "active" ]] && systemctl start "$svc" 2>/dev/null
            systemctl enable "$svc" 2>/dev/null
          fi
          ;;
        XINETD)
          if [[ -f "${BACKUP_DIR}/xinetd_telnet.bak" ]]; then
            cp -p "${BACKUP_DIR}/xinetd_telnet.bak" "$info" 2>/dev/null
            xinetd_restored=true
          fi
          ;;
      esac
    done < "${BACKUP_DIR}/telnet_service.meta"

    if [[ "$xinetd_restored" == true ]] && command -v systemctl >/dev/null 2>&1; then
      systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null || true
    fi

    rm -f "${BACKUP_DIR}/telnet_service.meta" "${BACKUP_DIR}/xinetd_telnet.bak" 2>/dev/null
    done_ok "수동 롤백 완료: Telnet 서비스 설정 복원"
    ;;

  U-62)
    require_file "${BACKUP_DIR}/banner_backup.meta"
    while IFS='|' read -r type path; do
      [[ -z "$type" ]] && continue
      case "$type" in
        FILE_EXISTS)
          bak_name="$(echo "$path" | tr '/' '_').bak"
          [[ -f "${BACKUP_DIR}/${bak_name}" ]] && cp -p "${BACKUP_DIR}/${bak_name}" "$path" 2>/dev/null
          ;;
        FILE_NOT_EXISTS)
          rm -f "$path" 2>/dev/null
          ;;
        SSH_CONFIG)
          [[ -f "${BACKUP_DIR}/sshd_config_banner.bak" ]] && cp -p "${BACKUP_DIR}/sshd_config_banner.bak" "$path" 2>/dev/null
          ;;
      esac
    done < "${BACKUP_DIR}/banner_backup.meta"

    rm -f \
      "${BACKUP_DIR}/banner_backup.meta" \
      "${BACKUP_DIR}/_etc_motd.bak" \
      "${BACKUP_DIR}/_etc_issue.bak" \
      "${BACKUP_DIR}/_etc_issue.net.bak" \
      "${BACKUP_DIR}/sshd_config_banner.bak" 2>/dev/null
    done_ok "수동 롤백 완료: 로그인 배너 설정 복원"
    ;;

  U-63)
    require_file "${BACKUP_DIR}/sudoers.meta"
    while IFS='|' read -r file orig_owner orig_perm; do
      [[ -z "$file" ]] && continue
      chown "$orig_owner" "$file" 2>/dev/null
      chmod "$orig_perm" "$file" 2>/dev/null
    done < "${BACKUP_DIR}/sudoers.meta"
    rm -f "${BACKUP_DIR}/sudoers.meta" 2>/dev/null
    done_ok "수동 롤백 완료: sudoers 권한 복원"
    ;;

  *)
    fail "미지원 롤백 코드: ${CODE}"
    ;;
esac
