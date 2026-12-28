#!/bin/sh
# shellcheck disable=SC2059
# shellcheck disable=SC2124
# shellcheck disable=SC2155
# shellcheck disable=SC2329
# shellcheck disable=SC3043
# shellcheck disable=SC2016
# shellcheck disable=SC2317

# TODO FEACHER Разобраться с DNS в Alpine linux. Пока в Alpine чистый список DNS для интерфейса сервера
# TODO FEACHER пересмотреть функции check ip, get ip что-то не нравится, можно улучшить

# shellcheck disable=SC2034
NC='\033[0m'

DRED='\033[0;31m'
DGREEN='\033[0;32m'
DORANGE='\033[0;33m'
DBLUE='\033[34m'
DPURPLE='\033[35m'
DCYAN='\033[36m'
DGRAY='\033[90m'

LRED='\033[91m'
LGREEN='\033[0;92m'
LORANGE='\033[0;93m'
LBLUE='\033[94m'
LPURPLE='\033[95m'
LCYAN='\033[96m'
LGRAY='\033[97m'

BLUE="${LBLUE}"
YELLOW="${LORANGE}"
ORANGE="${LORANGE}"
WHITE="${LGRAY}"
GREEN="${DGREEN}"
PURPLE="${LPURPLE}"
RED="${DRED}"

OS_RELEASE="/etc/os-release"
ARR_CMD='install uninstall client prepare test'
ARR_NAME_SERVICE='wg awg'

ACTION_CLIENT='a add new d del delete list l count c'
ACTION_CLIENT_ADD='a add new'
ACTION_CLIENT_DEL='d del delete'
ACTION_CLIENT_LIST='l list'

# DELIMITER_TITLE_CLIENT='[ ]'
# BEGIN_TITLE_CLIENT="###${DELIMITER_TITLE_CLIENT}+Client${DELIMITER_TITLE_CLIENT}+"
# END_TITLE_CLIENT="###${DELIMITER_TITLE_CLIENT}+END${DELIMITER_TITLE_CLIENT}+Client${DELIMITER_TITLE_CLIENT}+"

VARS_FOR_INSTALL="./vars4install.conf"
VARS_PARAMS="./params.conf"

DEF_SERVER_WG_NIC=wg0
DEF_SERVER_WG_IPV4=10.66.66.1
DEF_SERVER_WG_IPV4_MASK=24
DEF_SERVER_WG_IPV6=
#fc00:66:66:66::1
DEF_SERVER_WG_IPV6_MASK=
#64
DEF_SERVER_PORT=32124
DEF_CLIENT_DNS=1.1.1.1,1.0.0.1
DEF_ALLOWED_IPS=0.0.0.0/0,::/0
# DEF_CLIENT_MTU=1220

# Параметры обфускации AmneziaWG.   https://share.google/aimode/FGUQxhvGthzYoweKw
#                                   https://share.google/aimode/G9C45ndNJimMExDTr
# общие, должны совпадать и на серевере и на клиенте
NAME_PARAMS_OBFUSCATION_COMMON='S1 S2 S3 S4 H1 H2 H3 H4 HeaderProtectionKey RandomTrailers'
# клиентские, у каждого клиента могут быть разные, лучше даже должны быть разные у клиентов
NAME_PARAMS_OBFUSCATION_CLIENT='Jc Jmin Jmax I1 I2 I3 I4 I5 ContentPaddingAddition DisableCookies'
# сессионные, у каждой стороны (клиент-сервер) свои, и могут не совпадать между клиентами.
# Если их не использовать, то используются стнадртные AWG константы
NAME_PARAMS_OBFUSCATION_LOCAL='RekeyAfterTime RekeyTimeout RejectAfterTime KeepaliveTimeout MaxHandshakeAttempts'
ALL_AWG_DIRECTIVES="${NAME_PARAMS_OBFUSCATION_COMMON} ${NAME_PARAMS_OBFUSCATION_CLIENT} ${NAME_PARAMS_OBFUSCATION_LOCAL}"
# значения обфускации по умолчанию. Рабочий набор параметров (с маскировкой под QUIC)
DEF_AWG_S1=42
DEF_AWG_S2=88
DEF_AWG_S3=31
DEF_AWG_S4=64
DEF_AWG_H1=1482910452
DEF_AWG_H2=2819401283
DEF_AWG_H3=3591028471
DEF_AWG_H4=1928374655
DEF_AWG_HeaderProtectionKey=''
DEF_AWG_RandomTrailers=on

DEF_AWG_Jc=5
DEF_AWG_Jmin=64
DEF_AWG_Jmax=512
DEF_AWG_I1='<b 0xc00000000108><r 16><b 0x00010000><r 64>'
DEF_AWG_I2=''
DEF_AWG_I3=''
DEF_AWG_I4=''
DEF_AWG_I5=''
DEF_AWG_ContentPaddingAddition=''
DEF_AWG_DisableCookies=on

DEF_AWG_RekeyAfterTime=''
DEF_AWG_RekeyTimeout=''
DEF_AWG_RejectAfterTime=''
DEF_AWG_KeepaliveTimeout=''
DEF_AWG_MaxHandshakeAttempts=''

HIDDEN_STR='<<...HIDDEN...>>'
is_debug=0

file_sysctl='/etc/sysctl.d/wg.conf'
def_file_hand_params="./hand_params.conf"
def_path_out="./clients"
file_args='./last-args.conf'
is_file_args=''

oi6='[0-9a-fA-F]{1,4}'
ai4='((1?[0-9][0-9]?|2[0-4][0-9]|25[0-5])\.){3}(1?[0-9][0-9]?|2[0-4][0-9]|25[0-5])'

_pkg_index_updated=0

# Вывод всех сообщений
# $1 - строки сообщения, может быть несколько
#
# $msg_color - цвет для вывода строк, по-умолчанию $ORANGE
# пересенные среды:
#   $secret_after_equal - после первого знака '=' вывести строку замены HIDDEN_STR
#   $pipe_str_hidden - переопределяет строку замены HIDDEN_STR
#   $prefix_msg_line - префикс для каждой строки в сообщении
msg() {
    [ $# -eq 0 ] && return
    local color_b="${msg_color:-$ORANGE}"
    local color_e="${NC}"
    local line
    local name=""
    local value=""
    local s=''
    if [ -n "${prefix_msg_line}" ]; then
        prefix_msg_line="${prefix_msg_line}: "
    fi
    for line in "$@"; do
        local str="$line"
        # обработать строку в зависимости от переменных среды
        local str_hid="${pipe_str_hidden:-$HIDDEN_STR}"
        if [ -n "$secret_after_equal" ] && [ "$secret_after_equal" = "1" ]; then
            # строку вида NAME=value заменяем значением NAME=<переменной $str_hid
            case "$line" in
                *=*)
                    name="${str%%=*}"
                    value="${str#*=}"
                ;;
                *)
                    name="${str}"
                    value=""
                ;;
            esac            
            if [ -n "$value" ]; then
                str="$name=$str_hid"
            else
                str="$name"
            fi
        fi
        if [ -n "$secret_msg" ] && [ "$secret_msg" = "1" ]; then
            if [ -n "$str" ]; then
                str="$str_hid"
            fi
        fi
        # shellcheck disable=SC2154
        printf "${color_b}%s${NC}\n" "${prefix_msg_line}${str}" >&2
    done
}

# Вывод отладочной информации
debug() {
    if [ -n "${is_debug+x}" ] && [ "${is_debug}" -ne "0" ]; then
        msg_color="$GREEN" msg "$@"
    fi
}

# Вывод ошибок
err() {
    msg_color="${RED}" prefix_msg_line="ERR::" msg "$@"
}

# Вывод ошибок
warn() {
    msg_color="${DCYAN}" prefix_msg_line="${prefix_msg_line:-WARN ::}" msg "$@"
}

info(){
    msg_color="${DORANGE}" prefix_msg_line="${prefix_msg_line:-INFO ::}" msg "$@"
}

show_help() {
    # -a -c -d -e -f -h -i -k -l -n -o -p -r -s -u -w -x -6
    # -b -g -j -m -q -t -v -y -z 
    msg "Использование:"
    msg "wg-mgr.sh [command] [options]"
    msg "command (одна из [ ${ARR_CMD} ], по-умолчанию install):"
    msg "    install    - установка пакета wireguard и других, требующихся для работы (iptables, qrencode и др.)"
    msg "        options:"
    msg "            -c, --config <filename>        - файл с данными для инсталяции"
    msg "            -r, --rules-iptables <filename>- файл с правилами iptables (ip6tables)"
    msg "            -p, --params <filename>        - создается файл с уточненными данными после инсталяции"
    msg "            -d, --hand-params <filename>   - файл созданный вручную для определения дополнительных переменных"
    msg "            -i, --wg-nic <nic_name>        - имя интерфейса для установки сервера WIREGUARD"
    msg "                --ip4 <address/mask>       - IPv4 (ip/mask) сервера для установки сервера WIREGUARD"
    msg "                --ip6 <address/mask>       - IPv6 (ip/mask) сервера для установки сервера WIREGUARD"
    msg "                --all                      - получить список всех клиентов, не только управляемых"
    msg " "
    msg "    uninstall  - удаление пакета wireguard и других, установленных вместе с ним, а также удалить все созданные каталоги и файлы"
    msg " "
    msg "    prepare    - подготовить файл с данными для инсталяции"
    msg "        options:"
    msg "            -c, --config <filename> - файл для подготовки данных для инсталяции"
    msg "            -i, --wg-nic <nic_name>        - имя интерфейса для подготовки файла настроек для дальнейшей работы скрипта"
    msg "                --ip4 <address/mask>       - IPv4 (ip/mask) сервера для подготовки файла настроек для дальнейшей работы скрипта"
    msg "                --ip6 <address/mask>       - IPv6 (ip/mask) сервера для подготовки файла настроек для дальнейшей работы скрипта"
    msg " "
    msg "    client     - работа с клиентами: добавить, удалить, получить список"
    msg "        options:"
    msg "            -a, --action <action>          - указывает что делать: создать клиента, удалить клиента или получить список клиентов"
    msg "                                             значение должно быть из ACTION_CLIENT (add, del, list)"
    msg "                          a | add | new   :  создать файлы настроек для клиента на сервере и клиенте, файл QRcode для клиента"
    msg "                          d | del | delete:  удалить клиента из файла настроек сервера"
    msg "                          l | list        :  получить список клиентов из файла настроек сервера"
    msg "                          c | count       :  получить количество активных клиентов на текущий момент"
    msg "            -p, --params <filename>        - созданный при install файл с уточненными данными используется для создания файлов клиента"
    msg "            -d, --hand-params <filename>   - файл созданный вручную для определения дополнительных переменных для настройки клиентов"
    msg "            -i, --wg-nic <nic_name>        - имя интерфейса сервера для подключения клиента"
    msg "                --ip4 <address/mask>       - IPv4 (ip/mask) клиента"
    msg "                --ip6 <address/mask>       - IPv6 (ip/mask) клиента"
    msg "            -e, --allowed-ips, allowed_ips <network> - список ip адресов, которым разрешен доступ в формате 1.1.1.0/24,fdoo::0/64,2.2.2.2/32"
    msg "                                             по-умолчанию только адрес клиента"
    msg "                --dns <dns1,dns2>          - список ip адресов DNS"
    msg "            -n, --name <name client>       - имя клиента"
    msg "            -m, --mtu  <VALUE>             - значение mtu для интерфейса клиента (576-9000, при IPv6: 1280-9000)"
    msg "            -k, --keepalive                - постоянное подтверждение соединения,"
    msg "                                             время в секундах,через которое происходит посылка пакета для поддержания связи"
    msg "                                             Если равно 0, то не использовать эту функцию. Используется только если клиент за NAT"
    msg "                                             по-умолчанию 0"
    msg "                --all                      - выводить всех клиентов, а не только поддерживаемых"
    msg " "
    msg "common options:"
    msg "    -h, --help                 - описание использования скрипта"
    msg "        --debug                - вывод отладочных сообщений"
    msg "    -o, --out-path <path out>  - путь куда записываются файлы клиента,"
    msg "                                 если команда install, то создать каталог, если его нет"
    msg "                                 если команда new, то создать каталог, если его нет и записать в него файлы для клиента"
    msg "    -s, --service <NameService>- сервис, один из списка"
    msg "                                 [wg, awg]"
    msg "                                   wg      - Wireguard"
    msg "                                   awg     - AmneziaWG"
    msg "                                   По-умолчанию: wg (Wireguard)"
    msg "    -t, --option <StringOptios>- дополнительные опции, может встречаться от 0 до нескольких раз. Формат:"
    msg "                                 NAME_OPTION=VALUE_OPTION"
    msg "                                 Строка может содержать несколько опций разделенных ';'"
    msg "                                 Например:"
    msg "                                 SSH_PORT=22"
    msg "                                 NFT_NAT_NET=22"
    msg "                                 NFT_NAT_NET=22; NFT_LIST_TRUSN_WAN='test.md.dom, test2.dm.dom'"
    msg "                                 Если значение содержит [;\"], то згначение надо обрамлять одинарными кавычками    "
    msg "                                 и т.д."
    msg "    -6, --use-ipv6             - использовать IPv6 или нет для настройки локальных адресов WIREGUARD VPN. НЕ РЕАЛИЗОВАНО (пока)"
    msg "        --dry-run              - команду не выполнять, только показать"
    msg "    -u, --update-args          - флаг, что надо обновить файл с аргументами соответственно текущим аргументам командной строки"
    msg "    -U, --update-pkg           - обновить списки и версии системных пакетов (update/upgrade) перед выполнением"
    msg "    -w, --wg-path <path>       - путь к установленному Wireguard"
    msg "    -x, --allow-lxc            - флаг, что не блокировать установку WIREGUARD в контейнеры и VM LXD"
    msg "    -B  --no-backup            - отключить автоматическое резервное копирование конфигов перед изменением"
    msg " "
}

# helper для опеделения bool значения
# • "" (пусто) -> 1 (FALSE)
# • "0", "-0", "000" -> $(( $1 + 0 )) даст 0 -> 1 (FALSE)
# • "1", "2", "10", "-1" -> $(( $1 + 0 )) не равно 0 -> 0 (TRUE)
# • "yes", "YES", "True", "y", "on" -> 0 (TRUE)
# • "no", "false", "off", "abc", "-", "12abc" -> 1 (FALSE)
_is_true() {
    [ -z "$1" ] && return 1
    case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
        y|yes|true|on) return 0 ;;
        *[!0-9-]*) return 1 ;;
        *)
            # Это целое число (или одиночный '-'): проверяем через арифметику POSIX, что != 0
            [ "$(( $1 + 0 ))" -ne 0 ] 2>/dev/null
            ;;
    esac
}

# проверка отсутствующего значения у флагов с параметром
_need_arg() {
    if [ "$1" -lt 2 ]; then
        err "Опция '$2' требует указания значения."
        return 1
    fi
}

# Считывает булевый флаг: если $2 начинается с __EQ__, парсит значение и возвращает 0 (сдвиг на 1 нужен),
# иначе просто выставляет "1" и возвращает 1 (сдвиг на 1 не нужен).
# Результат записывается в переменную, имя которой передано в $1.
_read_bool_flag() {
    local _var_name="$1"
    local _next_arg="$2"
    case "${_next_arg}" in
        __EQ__*)
            local _raw="${_next_arg#__EQ__}"
            if _is_true "${_raw}"; then
                eval "${_var_name}=1"
            else
                case "$(printf '%s' "${_raw}" | tr '[:upper:]' '[:lower:]')" in
                    0|n|no|false|off)
                        eval "${_var_name}=0"
                        ;;
                    *)
                        err "Некорректное логическое значение: '${_raw}'"
                        return 2
                        ;;
                esac
            fi
            return 0
            ;;
        *)
            eval "${_var_name}=1"
            return 1
            ;;
    esac
}

# Возвращает доступную утилиту для генерации ключей (приоритет: $name_service -> wg)
_get_key_tool() {
    if [ -n "${name_service}" ] && command -v "${name_service}" >/dev/null 2>&1; then
        printf "%s" "${name_service}"
        return 0
    elif command -v wg >/dev/null 2>&1; then
        printf "%s" "wg"
        return 0
    fi
    return 1
}

# Резервное копирование конфигураций сервера и клиентов с ротацией старых архивов (включено по умолчанию, отключается --no-backup)
# -t BACKUP_DIR=dir  - путь куда резервировать конфиги, по-умолчанию "$(_join_path "${path_wg}" "backups")")"
# -t BACKUP_KEEP=num - сколько (num) резервных копий оставлять, по-умолчанию 10
_backup_configs() {
    debug "_backup_configs BEGIN ========================================="
    local _bkp_dir _bkp_keep
    _bkp_dir="$(get_item_str "$(get_value_hand_param 'BACKUP_DIR' "$(_join_path "${path_wg}" "backups")")" 'BACKUP_DIR')"
    _bkp_dir="$(realpath -m "${_bkp_dir}")"
    _bkp_keep="$(get_item_str "$(get_value_hand_param 'BACKUP_KEEP' '10')" 'BACKUP_KEEP')"

    local _ts
    _ts="$(date '+%Y%m%d_%H%M%S')"
    local _bkp_file="${_bkp_dir}/backup_${name_service}_${_ts}.tar.gz"

    # Собираем список существующих целей для бэкапа (без дублей, если файлы уже лежат внутри path_wg)
    local _targets=""
    local _real_wg
    _real_wg="$(realpath -m "${path_wg}")"

    if [ -d "${_real_wg}" ]; then
        # Проверяем, есть ли в path_wg что-то кроме самой папки backups
        if find "${_real_wg}" -mindepth 1 -maxdepth 1 ! -name "$(basename "${_bkp_dir}")" 2>/dev/null | grep -q .; then
            _targets="${_real_wg}"
        fi
    fi

    local _item _real_item
    # shellcheck disable=SC2154
    for _item in "${file_config}" "${file_params}" "${file_hand_params}" "${path_out}"; do
        [ -z "${_item}" ] && continue
        [ -e "${_item}" ] || continue
        _real_item="$(realpath -m "${_item}")"
        case "${_real_item}" in
            "${_real_wg}"|"${_real_wg}"/*) ;;
            *)
                _targets="$(printf '%s\n%s' "${_targets}" "${_real_item}")"
                ;;
        esac
    done

    _targets="$(_trim "${_targets}")"
    if [ -z "${_targets}" ]; then
        debug "Резервное копирование пропущено: файлы конфигурации ещё не созданы."
        debug "_backup_configs END ==========================================="
        return 0
    fi

    if [ -n "${dry_run}" ] && [ "${dry_run}" != "0" ]; then
        prefix_msg_line='DRY_RUN ::' msg_color="${PURPLE}" msg "Создать резервную копию в '${_bkp_file}'"
        debug "_backup_configs END ==========================================="
        return 0
    fi

    local _old_umask
    _old_umask="$(umask)"
    umask 077
    mkdir -p "${_bkp_dir}"
    chmod 0700 "${_bkp_dir}"

    local OLD_IFS="$IFS"
    IFS='
'
    set -f
    # shellcheck disable=SC2086
    set -- $_targets
    set +f
    IFS="$OLD_IFS"

        local _excl_file
    _excl_file="$(mktemp)"
    {
        printf "%s\n" "${_bkp_dir}"
        printf "%s\n" "$(basename "${_bkp_dir}")"
        printf "*.tmp.*\n"
    } > "${_excl_file}"


    if tar -X "${_excl_file}" -czf "${_bkp_file}" "$@" >/dev/null 2>&1; then
        rm -f "${_excl_file}"
        chmod 0600 "${_bkp_file}"
        umask "${_old_umask}"
        msg "Создана резервная копия: ${_bkp_file}"

        # Ротация старых бэкапов (оставляем последние _bkp_keep штук)
        if _validate_int "${_bkp_keep}" && [ "${_bkp_keep}" -gt 0 ] 2>/dev/null; then
            # shellcheck disable=SC2012
            ls -1t "${_bkp_dir}"/backup_"${name_service}"_*.tar.gz 2>/dev/null | awk -v keep="${_bkp_keep}" 'NR > keep' | while IFS= read -r _old_bkp; do
                [ -n "${_old_bkp}" ] && rm -f "${_old_bkp}"
            done
        fi

        debug "_backup_configs END ==========================================="
        return 0
    else
        rm -f "${_bkp_file}" "${_excl_file}"
        umask "${_old_umask}"
        err "Ошибка при создании резервной копии '${_bkp_file}'"
        debug "_backup_configs END ==========================================="
        return 1
    fi
}

set_var() {
    if [ -z "$1" ]; then
        return 1
    fi
    local vn="$1"
    local val="${3:-$2}"
    eval "${vn}='$(_escape_sq "${val}")'"
    return 0
}

# Проверить что текущий пользователь root, и если это не так, то прервать выполнение скрипта
check_root() {
    if is_root > /dev/null 2>&1; then
        debug "USER is root: YES"
    else
        err "Для запуска этого скрипта необходимо иметь права root."
        exit 1
    fi
}

# Вернуть в $? 0, если текущий пользователь root. Иначе вернуть 1
is_root() {
    local uid="$(id | sed -En 's/^.*uid=([0-9]*).*$/\1/p')"
    debug "USER id: ${uid}"
    debug "USER: $(id)"
    if [ "${uid}" -eq "0" ]; then
        # это root
        return 0
    else
        # это НЕ root
        return 1
    fi
}

_escape_sq() {
    printf "%s" "$1" | sed "s/'/'\\\\''/g"
}

# Подставляет аргументы $1, $2... в строку команды для красивого вывода в dry-run
# shellcheck disable=SC2154
# shellcheck disable=SC2086
_format_pipe_cmd() {
    local cmd_str="$1"
    shift
    # Экранируем двойные кавычки и обратные слеши в шаблоне, чтобы printf не сломался
    local safe_cmd="$(printf '%s' "$cmd_str" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    local str_hidden="[${pipe_str_hidden:-$HIDDEN_STR}]"
    # Запускаем sh в режиме без выполнения (только подстановка переменных в строку)
    #if [ -n "$pipe_secret" ] && [ "$pipe_secret" = "1" ]; then
    if [ "$pipe_secret" = "1" ]; then
        local arg
        local count=$#
        set --
        while [ $count -gt 0 ]; do
            set -- "$@" "$str_hidden"
            count=$((count - 1))
        done
        # sh -c "printf '%s' \"${safe_cmd}\"" _ "$str_hidden"
    fi
    sh -c "printf '%s' \"${safe_cmd}\"" _ "$@"
}

##
# USAGE:
# exec_pipe 'printf "%s\n" "$1" | grep "$2"' "$string" "$value"
# exec_pipe 'echo "$1" | grep "$2" | $3 >"$5"; echo "$4" >&2' "ertert 6 fdgdfg\nfgfdg dfgdfg fdgdfg" "6" 'grep e' '654p' '12345678'
# pipe_dry_run_ignore exec_pipe 'printf "%s\n" "$1" | grep "$2"' "$string" "$value" --- если надо выполнить обязательно, невзирая на аргумент --dry-run
# pipe_verbose=1 exec_pipe 'printf "%s\n" "$1" | grep "$2"' "$string" "$value"      --- если надо выполнить с выводом на экран результата выполнения
# pipe_secret=1 exec_pipe...                                                        --- сигнализирует что в команде есть секреты в режиме dry-run их не выводить
# pipe_secret=1 exec_pipe 'printf "%s\n" "$1" | grep "$2"' "$string" "$value"
# pipe_secret_result=1 exec_pipe...                                                 --- сигнализирует что в результате команде есть секреты и в режиме debug результат не выводить
# Возврат:
# RC из команды шела
##
# shellcheck disable=SC2154
# shellcheck disable=SC2086
exec_pipe() {
    local cmd_str="$1"
    local rc=0
    shift
    # Текст команды для выполнения
    local display_cmd="$(pipe_secret=${pipe_secret} _format_pipe_cmd "${cmd_str}" "$@")"
    # Выполнить команду если не определен dry_run, или dry_run=0, или pipe_dry_run_ignore=1,
    # т.е. если передан pipe_dry_run_ignore=1, то аргумент --dry-run игнорируется и команда выполняется всегда
    if [ -z "${dry_run}" ] || [ "${dry_run}" = "0" ] || [ "${pipe_dry_run_ignore}" = "1" ]; then
        # Выводим на экран ТОЛЬКО если включен is_debug И явно разрешен вывод (pipe_verbose=1)
        if [ -n "${is_debug}" ] && [ "${is_debug}" != "0" ] && [ "${pipe_verbose}" = "1" ]; then
            debug "${display_cmd}"
            printf "${GREEN}" >&2
            sh -c "${cmd_str}" _ "$@" >&2
            rc=$?
            printf "${NC}" >&2
        else
            sh -c "${cmd_str}" _ "$@" >/dev/null 2>&1
            rc=$?
        fi
    else
        prefix_msg_line='DRY_RUN ::' msg_color="${PURPLE}" msg "Выполнить команду: '${display_cmd}'"
    fi
    return $rc
}

# USAGE:
# res=$(exec_pipe_with_result 'printf "%s\n" "$1" | grep "$2"' "$string" "$value")
# res=$(exec_pipe_with_result 'echo "$1" | grep "$2" | $3 >"$5"; echo "$4" >&2' "ertert 6 fdgdfg\nfgfdg dfgdfg fdgdfg" "6" 'grep e' '654p' '12345678')
# если надо выполнить обязательно, невзирая на аргумент --dry-run, то
# pipe_dry_run_ignore exec_pipe 'printf "%s\n" "$1" | grep "$2"' "$string" "$value"
# если надо выполнить с выводом на экран результата выполнения, то
# pipe_verbose=1 exec_pipe 'printf "%s\n" "$1" | grep "$2"' "$string" "$value"
# pipe_secret=1 exec_pipe... сигнализирует что в команде есть секреты в режиме dry-run из не выводить
# pipe_secret=1 exec_pipe 'printf "%s\n" "$1" | grep "$2"' "$string" "$value"
# pipe_secret_result=1 exec_pipe... сигнализирует что в результате команде есть секреты и в режиме debug результат не выводить
# Возврат:
# Возврат:
# RC из команды шела
# shellcheck disable=SC2154
# shellcheck disable=SC2086
exec_pipe_with_result() {
    local res=''
    local rc=0
    local cmd_str="$1"
    shift
    # Текст команды для выполнения
    local display_cmd="$(pipe_secret=${pipe_secret} _format_pipe_cmd "${cmd_str}" "$@")"
    if [ -z "${dry_run}" ] || [ "${dry_run}" = "0" ] || [ "${pipe_dry_run_ignore}" = "1" ]; then
        if [ -n "${is_debug}" ] && [ "${is_debug}" != "0" ] && [ "${pipe_verbose}" = "1" ]; then
            debug "execute command: ${display_cmd}"
        fi
        res=$(sh -c "${cmd_str}" _ "$@")
        rc=$?
        # Даже при отладке не выводить на экран ничего, тут может быть секретная информация
        if [ -n "${is_debug}" ] && [ "${is_debug}" != "0" ] && [ "${pipe_verbose}" = "1" ]; then
            local tmp_res="$(pipe_secret=${pipe_secret_result} _format_pipe_cmd 'result: $1' "${res}")"
            debug "${tmp_res}"
        fi
    else
        prefix_msg_line='DRY_RUN ::' msg_color="${PURPLE}" msg "Выполнить команду: '${display_cmd}'"
    fi
    # if [ -z "${dry_run}" ] || [ "${dry_run}" -eq "0" ] || [ -n "${pipe_dry_run_ignore}" ]; then
    #     if [ -n "${is_debug}" ] && [ "${is_debug}" -ne "0" ] && [ "${pipe_verbose}" = "1" ]; then
    #         debug "exec_pipe_with_result: ${cmd_str}"
    #     fi
    #     res=$(sh -c "${cmd_str}" _ "$@")
    #     rc=$?
    # else
    #     printf "${PURPLE}Выполнить команду: '%s'${NC}\n" "${cmd_str}" >&2
    # fi
    printf "%s" "${res}"
    return $rc
}

# Проверить что строка $1 есть как отдельное слово в строке $2
str_in_strings() {
    debug "str_in_strings BEGIN ==================================="
    debug "Ищем '$1' в '$2'"
    if [ -z "$1" ] || [ -z "$2" ]; then return 1; fi
    case " $2 " in
        *" $1 "*)
            debug "'$1' есть в '$2'"
            debug 'str_in_strings END ====================================='
            return 0
        ;;
        *)
            debug "'$1' нет в '$2'"
            debug 'str_in_strings END ====================================='
            return 1
        ;;
    esac
}

# $1 - строка вида 'NAME1=VAL1'
# $2 - Префикс для имени экспортируемой переменной, $2$NAME
# $3 - список через пробелы разрешенных NAME, например 'install delete name_val1'. Если он пустой, то все можно
# shellcheck disable=SC2086
parse_option() {
    debug "parse_option BEGIN ==================================="
    if [ -z "$1" ]; then printf ""; return 1; fi
    local line="$1"
    local _prefix="$2"
    local allowed_cmd="$3"
    local is_export=0;
    local name="";
    local value="";
    case $1 in
        *=*)
            # распарсить Name= val на 'Name' и 'val'
            # убираем ведущие и завершающие пробелы
            name="$(_trim "${line%%=*}")"
            value="$(_trim "${line#*=}")"
            # Снимаем обрамляющие одинарные '...' или двойные "..." кавычки
            case "$value" in
                # \'*\') — шаблон для строк, которые начинаются и заканчиваются на одинарную кавычку ('...'). Обратный слэш экранирует кавычку, чтобы оболочка не восприняла её как начало строкового литерала.
                \'*\')
                    if [ "${#value}" -ge 2 ]; then
                        # удаляет первый символ из начала строки, если это одинарная кавычка (параметрическая подстановка # отрезает кратчайшее совпадение слева).
                        value="${value#\'}"
                        # удаляет последний символ с конца строки, если это одинарная кавычка (параметрическая подстановка % отрезает кратчайшее совпадение справа).
                        value="${value%\'}"
                    fi
                ;;
                # \'*\') — шаблон для строк, которые начинаются и заканчиваются на двойную кавычку ("..."). Обратный слэш экранирует кавычку, чтобы оболочка не восприняла её как начало строкового литерала.
                \"*\")
                    if [ "${#value}" -ge 2 ]; then
                        # удаляет первый символ из начала строки, если это одинарная кавычка (параметрическая подстановка # отрезает кратчайшее совпадение слева).
                        value="${value#\"}"
                        # удаляет последний символ с конца строки, если это одинарная кавычка (параметрическая подстановка % отрезает кратчайшее совпадение справа).
                        value="${value%\"}"
                   fi
                ;;
            esac

            # проверить , что Name состоит из [a-zA-Z_0-9]
            case "$name" in
                ''|*[!a-zA-Z0-9_]*)
                    is_export=0
                    warn "Пропускаем строку '${line}'. '$name' is NOT valid name variable"
                ;;
                *)
                    # не валидное имя переменной
                    debug "$name is valid name variable"
                    is_export=1
                ;;
            esac
            # shellcheck disable=SC2086
            if [ $is_export -eq 1 ] && [ -n "$allowed_cmd" ]; then
                # проверить есть ли такое Name в списке разрешенных
                if str_in_strings "$name" "$allowed_cmd" > /dev/null; then
                    is_export=1;
                else
                    is_export=0;
                fi
            fi
        ;;
        *)
            warn "Пропускаем строку '${line}'. Неверный формат, д.б. NAME=VALUE"
            is_export=0
        ;;
    esac
    # shellcheck disable=SC2086
    local res=1
    if [ $is_export -eq 1 ]; then
        local res=0
        secret_after_equal=1 debug  "${_prefix}$name=<value>"
        export "${_prefix}$name=$value"
    fi
    debug "parse_option END ====================================="
    # shellcheck disable=SC2086
    return $res
}

# Вычисляет переменную. Проверяет есть ли переменная ARG_$1 и если да, то берет ее значение
# иначе берет значение параметра $2, т.е. $2 - это значение по-умолчанию
# $1 - имя переменной
# $2 - значение переменной
get_value_hand_param(){
    debug "get_value_hand_param BEGIN ================================"
    # local ttt="$@"
    # debug "get_value_hand_param args: ${ttt}"
    local result=""
    if [ -n "$1" ]; then
        local name="$1"
        debug "Подготовим переменную $name"
        if [ -n "${2+x}" ] && [ -n "$2" ]; then
            result="$2"
        else
            # Безопасное чтение значения переменной по имени без исполнения содержимого
            eval "result=\${${name}:-}"
        fi
        local _is_arg_set
        eval "_is_arg_set=\${ARG_${name}+x}"
        if [ -n "${_is_arg_set}" ]; then
            eval "result=\${ARG_${name}}"
        fi
        local esc_result
        esc_result="$(_escape_sq "${result}")"
        printf "%s='%s'" "${name}" "${esc_result}"
    fi
    debug "get_value_hand_param END =================================="
    return 0
}

# $1 - строка вида 'NAME1=VAL1; NAME2 = VAL2; ' || 'NAME1=VAL1' || 'NAME1 = VAL1'
# $2 - Префикс для имени экспортируемой переменной, $2$NAME
# $3 - список через пробелы разрешенных NAME, например 'install delete name_val1'. Если он пустой, то все можно
parse_options() {
    debug "parse_options BEGIN ==================================="
    local _prefix="$2"
    local args="$1"
    local allowed_list="$3"
    local res=0

    # Разбиваем строку по ';' ТОЛЬКО вне одинарных и двойных кавычек
    local parts
    parts=$(printf "%s" "$args" | awk '
    {
        in_sq = 0; in_dq = 0; buf = "";
        n = length($0);
        for (i = 1; i <= n; i++) {
            c = substr($0, i, 1);
            if (c == "\047" && !in_dq) {
                in_sq = !in_sq;
                buf = buf c;
            } else if (c == "\"" && !in_sq) {
                in_dq = !in_dq;
                buf = buf c;
            } else if (c == ";" && !in_sq && !in_dq) {
                print buf;
                buf = "";
            } else {
                buf = buf c;
            }
        }
        if (length(buf) > 0) print buf;
    }')
    # Сохраняем исходный IFS
    local OLD_IFS="$IFS"
    IFS='
'
    set -f
    # shellcheck disable=SC2086
    set -- $parts
    set +f
    IFS="$OLD_IFS"
    local part
    for part in "$@"; do
        part="$(_trim "$part")"
        if [ -n "$part" ]; then
            if ! parse_option "$part" "$_prefix" "$allowed_list" > /dev/null; then
                res=1
            fi
        fi
    done
    debug "parse_options END ====================================="
    # shellcheck disable=SC2086
    return $res
}

# Обновление индексов репозиториев (один раз за запуск скрипта)
_update_pkg_index() {
    [ "${_pkg_index_updated}" = "1" ] && return 0
    if [ "${OS}" = "alpine" ]; then
        pipe_verbose=1 exec_pipe 'apk update'
    elif [ "${OS}" = "debian" ] || [ "${OS}" = "ubuntu" ]; then
        pipe_verbose=1 exec_pipe 'apt-get -y update'
    fi
    _pkg_index_updated=1
}

# Установка пакетов из списка
# usage:
# install_packages curl git bzip
# shellcheck disable=SC2086
install_packages() {
    debug "install_packages BEGIN ==================================="
    local rc=0
    local ttt="$@"
    debug "install_packages, args: ${ttt}"
    if [ -z "${OS}" ] || [ -z "${VERSION_ID}" ]; then
        local os_data="$(check_os 2)"
        OS="$(get_item_str "${os_data}" 'id')"
        VERSION_ID="$(get_item_str "${os_data}" 'version_id')"
    fi
    if [ -n "${ttt}" ]; then
        debug "install_packages, os_data: ${os_data}"
        if [ "${OS}" = 'debian' ] || [ "${OS}" = 'ubuntu' ] ; then
            # Если локальный кэш списков пакетов пуст — обновляем индексы, иначе apt-get install не найдет пакеты
            if [ -z "$(ls -A /var/lib/apt/lists 2>/dev/null)" ]; then
                _update_pkg_index
            fi
            local _cmd_='env DEBIAN_FRONTEND=noninteractive apt-get install -y'
        elif [ "${OS}" = 'alpine' ]; then
            if [ -z "$(ls -A /var/cache/apk 2>/dev/null)" ] && [ ! -f /lib/apk/db/scripts.tar ]; then
                _update_pkg_index
            fi
            local _cmd_='apk add'
        else
            local _cmd_=''
        fi
        if [ -n "${_cmd_}" ]; then
            debug "install_packages, выполняемая команда: ${_cmd_} $ttt"
            pipe_verbose=1 exec_pipe '$1 $2' "${_cmd_}" "${ttt}"
            # или можно так
            # local _cmd_='apk add $1' || local _cmd_='apt-get install -y $1'
            # exec_pipe "${_cmd_}" "${ttt}"
            local rc=$?
            debug "rc: $rc"
            if [ "${rc}" -ne "0" ]; then
                err "Ошибка установки пакетов: '${_cmd_}' ${ttt}"
                err "Проверьте подключение к интернету и настройки пакетного менеджера."
                exit 1
            fi
        fi
    fi
    debug "install_packages END --==================================="
    return $rc
}

# Вернуть имя сервиса в зависимости от OS, $name_service(wg || awg) и имени интерфейса $WG_NIC 
_get_name_quick_tool() {
    if [ -z "$1" ]; then return 1; fi
    printf "%s"  "${name_service}-quick"
}

# Вернуть имя сервиса в зависимости от OS, $name_service(wg || awg) и имени интерфейса $WG_NIC 
get_name_sys_service() {
    if [ -z "${OS}" ] || [ -z "${VERSION_ID}" ]; then
        local os_data="$(check_os 2)"
        OS="$(get_item_str "${os_data}" 'id')"
    fi
    # имя утилиты
    local _sn=""
    if _sn="$(_get_name_quick_tool "${name_service}")"; then
        if [ "${OS}" = 'debian' ] || [ "${OS}" = 'ubuntu' ]; then
            local _sn="${_sn}@${SERVER_WG_NIC}"
        elif [ "${OS}" = 'alpine' ]; then
            local _sn="${_sn}.${SERVER_WG_NIC}"
        fi
    fi
    printf "%s\n" "$_sn"
}

# $1 -  имя интерфейса WG (AWG. Если пустой,
#       то $nic_name, затем SERVER_WG_NIC
get_name_conf_file_wg() {
    # echo "/etc/wireguard/${NAME_CONF_FILE}.conf"
    local _nic="${1:-"${nic_name:-${SERVER_WG_NIC}}"}"
    local res="$(realpath -m "$(_join_path "${path_wg}" "${_nic}.conf")")"
    printf '%s' "${res}"
}

# Выполнить команду для сервиса wg|awg
# $1 - команда (start|stop...)
# shellcheck disable=SC2120
restart_wg() {
    local _srv="$(get_name_sys_service)"
    local _cmd="${1:-restart}"
    if [ "${name_service}" = "awg" ] && [ "${_cmd}" != "stop" ]; then
        if ! lsmod | grep -q '^amneziawg'; then
            pipe_verbose=1 exec_pipe 'modprobe amneziawg'
        fi
    fi
    if [ -n "${_srv}" ]; then
        pipe_verbose=1 exec_pipe 'service $1 $2' "${_srv}" "${_cmd}"
    fi
}

# Проверить что первый символ в строке, заданной в 1-ом аргументе, это символ, который задан во 2-ом аргументе
_startswith() {
  _str="$1"
  _sub="$2"
  echo "$_str" | grep -- "^$_sub" >/dev/null 2>&1
}

# Проверить что последний символ в строке, заданной в 1-ом аргументе, это символ, который задан во 2-ом аргументе
_endswith() {
  _str="$1"
  _sub="$2"
  echo "$_str" | grep -- "$_sub\$" >/dev/null 2>&1
}

_validate_int() {
    if [ -z "$1" ] || [ "$1" = "0" ]; then return 0; fi
    # shellcheck disable=SC2003
    # shellcheck disable=SC2086
    r=$(expr 0 + $1 2>/dev/null)
    # shellcheck disable=SC2181
    if [ "$?" = "0" ]; then return 0; fi
    #if expr 0 + $v 2>/dev/null >&2; then return 0; fi
    return 1
}

# Валидация MTU
_validate_mtu() {
    local _val="$1"
    [ -z "${_val}" ] && return 1
    local _min_mtu=576
    # if [ -n "${use_ipv6}" ] && [ "${use_ipv6}" != "0" ] && [ -z "$ipv4" ]; then
    if [ -n "${use_ipv6}" ] && [ "${use_ipv6}" != "0" ]; then
        _min_mtu=1280
    fi
    local _max_mtu=9000
    if _validate_int "${_val}" && [ "${_val}" -ge "${_min_mtu}" ] 2>/dev/null && [ "${_val}" -le "${_max_mtu}" ] 2>/dev/null; then
        printf "%s" "${_val}"
        return 0
    else
        msg "Некорректное значение MTU: '${_val}' (допустимый диапазон: ${_min_mtu}-${_max_mtu})."
        return 1
    fi
}

# проверить OS:
#   debian >=10
#   raspbian >=10
#   ubuntu >=18.4
#   alpine
# Так же можно проинициализировать ОС под себя (см. например если ОС Alpine)
# АРГУМЕНТЫ:
# $1 - как выводить сообщения
#   =0, то вывод красным цветом
#   =1, то вывод оранжевым цветом
#   =2, то НЕ выводить сообщений
# ВОЗВРАТ:
# $?
#   =0, поддерживаемая ОС
#   =1, НЕ поддерживаемая ОС
# shellcheck disable=SC2086
check_os() {
    debug "check_os BEGIN ==================="
    debug "check_os args: $*"
    debug "check_os args: $*"
    if [ -z "$*" ] || [ "${1}" = "0" ]; then
        # выводить сообщение как ошибку, красным цветом
        local is_out_err=0
    elif [ "${1}" = "1" ]; then
        # выводить сообщение как предупреждение, оранжевым цветом
        local is_out_err=1
    elif [ "${1}" = "2" ]; then
        # НЕ выводить сообщение вообще
        local is_out_err=2
    else
        local is_out_err=0
    fi
    local res_exit=0
    # shellcheck source=/dev/null
    . "${OS_RELEASE}"
    OS="${ID}"
    if [ "${OS}" = "debian" ] || [ "${OS}" = "raspbian" ]; then
        if [ "${VERSION_ID}" -lt "10" ]; then
            local _msg_="Ваша версия Debian (${VERSION_ID}) не поддерживается. Используйте Debian 10 Buster или старше"
            if [ "${is_out_err}" -eq "0" ]; then
                err "${_msg_}"
            elif [ "${is_out_err}" -eq "1" ]; then
                msg "${_msg_}"
            fi
            # exit 1
            local res_exit=1
        fi
        OS=debian # overwrite if raspbian
    elif [ "${OS}" = "ubuntu" ]; then
        RELEASE_YEAR=$(echo "${VERSION_ID}" | cut -d'.' -f1)
        if [ "${RELEASE_YEAR}" -lt "18" ]; then
            local _msg_="Ваша версия Ubuntu (${VERSION_ID}) не поддерживается. Используйте Ubuntu 18.04 or старше"
            if [ "${is_out_err}" -eq "0" ]; then
                err "${_msg_}"
            elif [ "${is_out_err}" -eq "1" ]; then
                msg "${_msg_}"
            fi
            # exit 1
            local res_exit=1
        fi
    # elif [ -e '/etc/alpine-release' ]; then
    elif [ "${OS}" = "alpine" ]; then
        # OS=alpine
        # установить требуемые пакеты
        # проверить что установлен coreutils, и если нет, то добавть в список устанавливаемых пакетов
        debug "OS: alpine"
    else
        local _msg_="Этот установщик на данный момент поддерживает только Debian, Ubuntu и Alpine"
        if [ "${is_out_err}" -eq "0" ]; then
            err "${_msg_}"
        elif [ "${is_out_err}" -eq "1" ]; then
            msg "${_msg_}"
        fi
        # exit 1
        local res_exit=1
    fi
    debug "OS: ${OS}"
    debug "VERSION_ID: ${VERSION_ID}"
    debug "res_exit: ${res_exit}"
    debug "check_os END ====================="
    printf "%s" "id=${OS}; version_id=${VERSION_ID}; notsupported=${res_exit}"
    return ${res_exit}
}

# вытащить из строки вида "имя1=знач1; имя2=знач2 имя3=знач3..." значение по имени
# $1    - строка с переменными
# $2    - имя переменной
# $3    - значение по-умолчанию
get_item_str_old() {
    if [ -n "${1}" ]; then
        local val="$(echo "${1}" | sed -En "s/^(.*[; \t])??(${2})\s*=\s*([^'\";][^; ]*|[\"][^\"]*\"|['][^']*')[; \t]?.*$/\3/p")"
        if [ -z "${val}" ]; then
            if [ -n "$3" ]; then
                local val="$3"
                local res=0
            else
                local val=""
                local res=1
            fi
        else
            local res=0
        fi
        printf "%s" "${val}"
    else
        printf ''
        local res=1
    fi
    # shellcheck disable=SC2086
    return $res
}

# Вытащить из строки вида "имя1='знач1'; имя2=знач2 ..." значение по имени
# $1 - строка с переменными
# $2 - имя переменной
# $3 - значение по-умолчанию
# shellcheck disable=SC2086
get_item_str() {
    if [ -z "${1}" ] || [ -z "${2}" ]; then
        printf '%s' "${3:-}"
        [ -n "${3}" ] && return 0 || return 1
    fi

    local val
    val=$(printf '%s' "${1}" | awk -v key="${2}" '
    BEGIN {
        found = 0
    }
    {
        # Ищем key= в строке
        str = $0
        while (match(str, "(^|[; \t])" key "[ \t]*=")) {
            # Обрезаем до начала значения после "="
            pos = RSTART + RLENGTH
            rest = substr(str, pos)
            sub(/^[ \t]+/, "", rest)
            
            # Если значение в одинарных кавычках (учитывая '\'' внутри)
            if (substr(rest, 1, 1) == "\047") {
                val = ""
                i = 2
                len = length(rest)
                while (i <= len) {
                    c = substr(rest, i, 1)
                    if (c == "\047") {
                        # Проверяем, не экранированная ли это кавычка '\''
                        if (substr(rest, i, 4) == "\047\\\047\047") {
                            val = val "\047"
                            i += 4
                            continue
                        } else {
                            found = 1
                            break
                        }
                    }
                    val = val c
                    i++
                }
                if (found) { printf "%s", val; exit 0 }
            }
            # Если значение в двойных кавычках
            else if (substr(rest, 1, 1) == "\"") {
                val = ""
                i = 2
                len = length(rest)
                while (i <= len) {
                    c = substr(rest, i, 1)
                    if (c == "\\" && i < len) {
                        val = val substr(rest, i+1, 1)
                        i += 2
                        continue
                    }
                    if (c == "\"") {
                        found = 1
                        break
                    }
                    val = val c
                    i++
                }
                if (found) { printf "%s", val; exit 0 }
            }
            # Если значение без кавычек (до ; или пробела)
            else {
                match(rest, /^[^; \t]*/)
                val = substr(rest, RSTART, RLENGTH)
                printf "%s", val
                found = 1
                exit 0
            }
            str = substr(str, pos)
        }
        if (!found) exit 1
    }')

    local rc=$?
    if [ $rc -ne 0 ] || [ -z "${val}" ]; then
        if [ -n "${3+x}" ] && [ -n "${3}" ]; then
            printf '%s' "${3}"
            return 0
        else
            printf ''
            return 1
        fi
    fi
    printf '%s' "${val}"
    return 0
}

# Пересборка модуля ядра amneziawg через DKMS (актуально после обновления ядра в Debian/Ubuntu)
_rebuild_awg_dkms() {
    [ "${name_service}" != "awg" ] && return 0
    if [ "${OS}" != "debian" ] && [ "${OS}" != "ubuntu" ]; then
        return 0
    fi
    command -v dkms >/dev/null 2>&1 || return 0

    # Узнаем версию модуля amneziawg, зарегистрированную в DKMS
    local _awg_ver
    _awg_ver="$(dkms status 2>/dev/null | sed -En 's|^amneziawg[/, ]+([^,: ]+).*|\1|p' | head -n 1)"
    [ -z "${_awg_ver}" ] && return 0

    debug "Пересборка модуля ядра amneziawg/${_awg_ver} через DKMS..."
    # Убедимся, что стоят заголовки для текущего и мета-пакет для новейшего ядра
    local _arch
    _arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
    pipe_verbose=1 exec_pipe 'DEBIAN_FRONTEND=noninteractive apt-get install -y "linux-headers-$1" "linux-headers-$2"' "$(uname -r)" "${_arch}"

    # Пересобираем модуль для всех ядер, присутствующих в /lib/modules
    local _kdir _kver
    for _kdir in /lib/modules/*; do
        [ -d "${_kdir}" ] || continue
        _kver="$(basename "${_kdir}")"
        pipe_verbose=1 exec_pipe 'dkms install -m amneziawg -v "$1" -k "$2" --force' "${_awg_ver}" "${_kver}"
    done

    # Подгружаем модуль в текущее ядро (если его ещё нет)
    if ! lsmod | grep -q '^amneziawg'; then
        pipe_verbose=1 exec_pipe 'modprobe amneziawg'
    fi
}

# Начальная инициализация перед выполнением скриптом основной части
# shellcheck disable=SC2120
o_init_os() {
    debug "init_os BEGIN ==============================="
    debug "init_os args: $*"
    local os_data="$(check_os 2)"
    local _os_="$(get_item_str  "${os_data}" "id")"
    OS="${_os_}"
    VERSION_ID="$(get_item_str  "${os_data}" "version_id")"
    if [ "${_os_}" = "alpine" ]; then
        # OS=alpine
        pipe_verbose=1 exec_pipe 'apk update'
        # установить требуемые пакеты
        # проверить что установлен coreutils, и если нет, то добавить в список устанавливаемых пакетов
        if apk list --installed | grep coreutils > /dev/null 2>&1; then
            local list_packet=''
        else
            local list_packet='coreutils'
        fi
        # проверить что установлен virt-what, и если нет, то добавить в список устанавливаемых пакетов
        if ! command -v virt-what >/dev/null 2>&1; then
                local list_packet="${list_packet} virt-what"
        fi
        # проверить что установлен sed совместимый с GNU, и если нет, то добавить в список устанавливаемых пакетов
        if ! sed --version >/dev/null 2>&1; then
            local list_packet="${list_packet} sed"
        fi
        install_packages "${list_packet}"
    elif [ "${_os_}" = "debian" ] || [ "${_os_}" = "ubuntu" ]; then
        printf "${GREEN}"
        pipe_verbose=1 exec_pipe 'apt-get -y update'
        printf "${NC}"
    fi
    debug "init_os END ================================="
}

# shellcheck disable=SC2120
init_os() {
    debug "init_os BEGIN ==============================="
    debug "init_os args: $*"
    local os_data="$(check_os 2)"
    local _os_="$(get_item_str "${os_data}" "id")"
    OS="${_os_}"
    VERSION_ID="$(get_item_str "${os_data}" "version_id")"

    # Полное обновление пакетов выполняем ТОЛЬКО при наличии флага --update-pkg
    if [ "${update_pkg}" = "1" ]; then
        _update_pkg_index
        if [ "${OS}" = "alpine" ]; then
            pipe_verbose=1 exec_pipe 'apk upgrade'
        elif [ "${OS}" = "debian" ] || [ "${OS}" = "ubuntu" ]; then
            pipe_verbose=1 exec_pipe 'DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade'
            _rebuild_awg_dkms
        fi
    fi

    if [ "${OS}" = "alpine" ]; then
        local list_packet=''
        if ! apk list --installed 2>/dev/null | grep -q coreutils; then
            list_packet='coreutils'
        fi
        if ! command -v virt-what >/dev/null 2>&1; then
            list_packet="${list_packet} virt-what"
        fi
        if ! sed --version >/dev/null 2>&1; then
            list_packet="${list_packet} sed"
        fi
        list_packet="$(_trim "${list_packet}")"
        if [ -n "${list_packet}" ]; then
            install_packages "${list_packet}"
        fi
    fi
    debug "init_os END ================================="
}

# Проверить что допустимые виртуалки
check_virt() {
    # if which virt-what &>/dev/null; then
    debug "check_virt BEGIN ==================="
    if command -v virt-what >/dev/null; then
        VIRT=" $(virt-what | sed ':a;N;$!ba;s/\n/ /g') "
    else
        VIRT=" $(systemd-detect-virt | sed ':a;N;$!ba;s/\n/ /g') "
    fi
    # VIRT=" kvm openvz "
    debug "VIRTUAL SYSTEM: =${VIRT}="
    local v_openvz="$(_trim "$(echo "${VIRT}" | sed -En 's/.*( openvz ).*/\1/p')")" #| sed -n 's/^[[:space:]]*//; s/[[:space:]]*$//p')"
    debug "v_openvz: =${v_openvz}="
    if [ -n "${v_openvz}" ]; then
        err "OpenVZ не поддерживается"
        exit 1
    fi
    local v_lxc="$(_trim "$(echo "${VIRT}" | sed -En 's/.*( lxc ).*/\1/p')")" # | sed -n 's/^[[:space:]]*//; s/[[:space:]]*$//p')"
    debug "v_lxc: =${v_lxc}="
    if [ -n "${v_lxc}" ]; then
        info \
            "LXC не поддерживается." \
            "Технически WireGuard может работать в контейнере LXC," \
            "но есть проблемы с модулями ядра и с настройкой Wireguard в контейнере."
        if [ -z "${allow_lxc}" ] || [ "${allow_lxc}" -eq "0" ]; then
            err \
                "На данный момент режим игнорирования этой ситуации выключен и работа скрипта прервется." \
                "Если хотите проигнорировать это условие и установить WIREGUARD в контейнер LXD используйте аргумент --allow-lxc (-x)."
            exit 1
        else
            info \
                "Включен режим игнорирования этой ситуации и работа продолжится на Ваш страх и риск." \
                "Чтобы выключить данный режим НЕ используйте аргумент --allow-lxc (-x)."
        fi
    fi
    debug "check_virt END ====================="
}

# TRIM
# Убрать м слева, и справа в строке $1 символы $2
# $2 по-умолчанию символьные пробелы \s (пробелы, табы, перевод строки)
_trim() {
    local char="$2"
    if [ -z "${char}" ]; then
        local char='\s'
    elif [ "${char}" = '/' ]; then
        local char='\/'
    elif [ "${char}" = '.' ]; then
        local char='\.'
    fi
    local res="$(echo "${1}" | sed -E "s/^$char*//; s/$char*$//")"
    printf "%s" "${res}"
}

# LEFT TRIM
# Убрать слева в строке $1 символы $2
# $2 по-умолчанию символьные пробелы \s (пробелы, табы, перевод строки)
_ltrim() {
    local char="$2"
    if [ -z "${char}" ]; then
        local char='\s'
    elif [ "${char}" = '/' ]; then
        local char='\/'
    elif [ "${char}" = '.' ]; then
        local char='\.'
    fi
    local res="$(echo "${1}" | sed -E "s/^$char*//")"
    printf "%s" "${res}"
}

# RIGHT TRIM
# Убрать справа в строке $1 символы $2
# $2 по-умолчанию символьные пробелы \s (пробелы, табы, перевод строки)
_rtrim() {
    local char="$2"
    if [ -z "${char}" ]; then
        local char='\s'
    elif [ "${char}" = '/' ]; then
        local char='\/'
    elif [ "${char}" = '.' ]; then
        local char='\.'
    fi
    local res="$(echo "${1}" | sed -E "s/$char*$//")"
    printf "%s" "${res}"
}

# Если путь не начинается / (т.е. не абсолютный), или не начинается с ./ ил с ../
# то добавить в начало ./
_add_current_dot() {
    printf "$(echo "${1}" | sed -E 's/^(\.{1,2})$/\1\//; /^[^/]/!b; /^\.{1,2}\//!s/^/.\//')"
}

# Сложить две части пути
_join_path() {
    # debug "_join_path BEGIN =========================="
    local args="$@"
    # debug "ARGS: $args"
    if ! _startswith "$2" '/'; then
        local first="$(_rtrim "$1" '/')"
        local res="${first}/${2}"
    else
        warn "Нельзя соединить каталоги $1 и $2, так как 2-й каталог является абсолютным"
        local res="${2}"
    fi
    printf "%s" "${res}"
    # debug "_join_path END; res: ${res} ============================"
}

# Проверить наличие файла
# ${1} (обязательный) - если !=0, то прерывать выполнение скрипта
# ${2} (обязательный) - имя файла для проверки
# ${3} (не обязательный) - сообщение об ошибке, по-умолчанию: Невозможно найти файл ${2}
check_file_exists() {
    local err_msg="${3:-Невозможно найти файл ${2}}"
    if [ ! -f "${2}" ]; then
        # нет файла
        if [ "${1}" = "0" ]; then
            warn "${err_msg}"
        else
            err "${err_msg}"
            # shellcheck disable=SC2086
            exit ${1}
        fi
        return 1
    else
        return 0
    fi
}

# установить права на каталог, его подкаталоги и файлы
# $1 - каталог, по-умолчанию './'
# $2 - маска файлов, по-умолчанию '*'
set_mode() {
    debug "set_mode BEGIN ==============================="
    local _ct _fm
    local _regex='-name'
    if [ -z "$1" ]; then
        _ct='./'
    else
        _ct="$1"
    fi
    if [ -z "$2" ]; then
        _fm='*.sh'
    else
        _fm="$2"
    fi
    local opt_rtype=''
    if [ -n "$pipe_find_regex" ] && [ "$pipe_find_regex" -ne "0" ]; then
        _regex='-regex'

        local os_data="$(check_os 2)"
        ID="$(get_item_str "${os_data}" 'id')"
        if [ ! "$ID" = 'alpine' ]; then
            opt_rtype="-regextype posix-egrep"
        fi
    fi
    pipe_verbose=$pipe_verbose exec_pipe 'find "$1" -type d -exec chmod 0700 {} \;' "${_ct}"
    pipe_verbose=$pipe_verbose exec_pipe 'find "$1" -type f -exec chmod 0600 {} \;'  "${_ct}" 
    pipe_verbose=$pipe_verbose exec_pipe 'find "$1" $4 -type f $2 "$3" -exec chmod 0700 {} \;' "${_ct}" "${_regex}" "${_fm}" "${opt_rtype}"
    debug "set_mode END =================================="
}

# Запрос
_question() {
    debug "_question BEGIN ========================"
    # debug "_question args: '$@'"
    local _title_="$1"
    # Проверить, что опция -e поддерживается у read и подготовить к запуску read
    {
        # shellcheck disable=SC2162
        # shellcheck disable=SC3045
        echo "test" | read -e _check > /dev/null 2>&1
    } > /dev/null 2>&1
    local t=$?
    if [ "$t" -eq "0" ]; then
        local is_opt_e=' -e '
        local is_opt_i=" -i ${2} "
    else
        local is_opt_e=''
        local is_opt_i=''
        [ -n "${3}" ] && local _title_="${_title_} (default ${2})"
    fi
    # запросить
    # shellcheck disable=SC2229
    # shellcheck disable=SC2086
    # shellcheck disable=SC3045
    read -rp "${_title_}: " $is_opt_e $is_opt_i res_var
    printf "%s" "${res_var}"
    debug "_question END ==========================="
}

# Проверить что строка является валидным адресом IPv4
# Если валидный - возвращается 0, 
# Иначе - возвращается 1
check_ipv4_addr() {
    # debug "check_ipv4_addr arg1: ${1} ========================"
    if [ -n "${1}" ]; then
        r=$(echo "${1}" | sed -En "/(^|\s)$ai4(\s|$)/p")
        # if [ -n "$r" ]; then local res=1; else local res=0; fi
        if [ -n "$r" ]; then
            # валидный адрес
            return 0
        else
            # НЕ валидный адрес
            return 1
        fi
    else
        # НЕ валидный адрес
        return 1
    fi
}

# Проверить что строка является валидной маской IPv4 (число 0-32)
# Если валидная - возвращается 0, 
# Иначе - возвращается 1
check_ipv4_mask() {
    debug "check_ipv4_mask arg1: ${1} ===================="
    if [ -n "${1}" ]; then
        # убрать все лишнее кроме первой группы цифр
        val=$(echo "${1}" | sed -En "s/^[^0-9]*([0-9]*)[^0-9]?.*$/\1/p")
        debug "Выделенное число для маски: ${val}"
        # POSITIVE LOOKHEAD ^[^0-9:]*([1-9](?=[^0-9])|1|2[0-9](?=[^\d])|[3][0-2](?=[^\d])).*$
        #                   ^[^0-9:]*([1-9](?=[^0-9])|1[0-9](?=[^\d])|2[0-9](?=[^\d])|3[0-2](?=[^\d]))$
        # POSITIVE LOOKHEAD не работает  в sed
        # проверить маска ipv4 валидная, т.е. что это число от 1 до 32
        r=$(echo "${val}" | sed -En "/^([1-9]|(1|2)[0-9]|3[0-2])$/p")
        if [ -n "$r" ]; then
            # валидная маска
            return 0
        else
            # НЕ валидная маска
            return 1
        fi
    else
        # НЕ валидная маска
        return 1
    fi
}

# Проверить что строка является валидным адресом IPv6
# Если валидный - возвращается 0, 
# Иначе - возвращается 1
check_ipv6_addr() {
    debug "check_ipv6_addr arg1: ${1} =========================="
    if [ -n "${1}" ]; then
        r=$(echo "${1}" | sed -En "/(^|\s)(($oi6:){7,7}$oi6|($oi6:){1,7}:|($oi6:){1,6}:$oi6|($oi6:){1,5}(:$oi6){1,2}|($oi6:){1,4}(:$oi6){1,3}|($oi6:){1,3}(:$oi6){1,4}|($oi6:){1,2}(:$oi6){1,5}|$oi6:((:$oi6){1,6})|:((:$oi6){1,7}|:)|fe80:(:$oi6){0,4}%[0-9a-zA-Z]{1,}|::(ffff(:0{1,4}){0,1}:){0,1}$ai4|($oi6:){1,4}:$ai4)($|\s)/p")
        if [ -n "$r" ]; then
            # валидный адрес
            return 0
        else
            # НЕ валидный адрес
            return 1
        fi
    else
        # НЕ валидный адрес
        return 1
    fi
}

# Проверить что строка является валидной маской IPv6 (число 0-128)
# Если валидная - возвращается 0, 
# Иначе - возвращается 1
check_ipv6_mask() {
    # local res=0
    debug "check_ipv6_mask BEGIN arg1: ${1} =========================="
    if [ -n "${1}" ]; then
        # убрать все лишнее кроме первой группы цифр
        val=$(echo "${1}" | sed -En "s/^[^0-9]*([0-9]*?).*$/\1/p")
        debug "Выделенное число для маски: ${val}"
        # проверить, что это число от 1 до 128
        r=$(echo "${val}" | sed -En '/^([1-9]|(1|2|3|4|5|6|7|8|9)[0-9]|1[0-1][0-9]|12[0-8])$/p')
        if [ -n "$r" ]; then
            # валидная маска
            return 0
        else
            # НЕ валидная маска
            return 1
        fi
    else
        # НЕ валидная маска
        return 1
    fi
}

# Распарсить строку IPv4 в адрес и маску
# $1 - ipv4/mask
# $2 - ip адрес по-умолчанию
# $3 - маска по-умолчанию
# $4 - флаг что для возврата, если в ${1} ошибочные адрес или маска, то будут подставляться или "${2}" или "${3}"
#      если он присутствует и не равен 0, то будут подстановки
#      если он отсутствует или   равен 0, то подстановок не будет и вместо ошибочного элемента будет возвращаться "" (пустая строка)
get_ip_mask_4() {
    ip_full=$1
    # debug "get_ip_mask_4 BEGIN ================================="
    # debug "ARGS: ${ip_full}"
    if [ -z "$4" ] || [ "$4" = "0" ]; then
        local flag_use_def=0
    else
        local flag_use_def=1
    fi
    # разделить на ip адрес и маску (ipv4/mask)
    local ip="$(echo "${ip_full}"   | sed -En "s/^[^0-9/]*([0-9.]*)(\/([0-9]*)|[^/]?).*$/\1/p")"
    local mask="$(echo "${ip_full}" | sed -En "s/^[^0-9/]*([0-9.]*)(\/([0-9]*)|[^/]?).*$/\3/p")"
    # Проверить что это ip
    if ! check_ipv4_addr "${ip}" > /dev/null; then
        if [ "${flag_use_def}" = "1" ]; then
            local ip="${2}"
        else
            local ip=""
        fi
    fi
    if ! check_ipv4_mask "${mask}"; then
        if [ "${flag_use_def}" = "1" ]; then
            mask="${3}"
        else
            mask=""
        fi
    fi
    # debug "ip=${ip}; mask=${mask}"
    # debug "get_ip_mask_4 END ================================="
    printf "%s" "ip=${ip}; mask=${mask}"
}

# Распарсить строку IPv6 в адрес и маску
# $1 - ipv6/mask
# $2 - ip адрес по-умолчанию
# $3 - маска по-умолчанию
# $4 - флаг что для возврата, если в ${1} ошибочные адрес или маска, то будут подставляться или "${2}" или "${3}"
#      если он присутствует и не равен 0, то будут подстановки
#      если он отсутствует или   равен 0, то подстановок не будет и вместо ошибочного элемента будет возвращаться "" (пустая строка)
# Возвращает строку в формате 'ip=[addr_ipv6]; mask=[mask_ipv6]'
get_ip_mask_6() {
    local ip_full="$1"
    local args="$@"
    # debug "get_ip_mask_6 BEGIN ================================"
    # debug "ARGS: ${args}"
    local si6='0-9a-fA-F:'
    if [ -z "$4" ] || [ "$4" = "0" ]; then
        local flag_use_def=0
    else
        local flag_use_def=1
    fi
    # разделить на ip адрес и маску (ipv4/mask)
    local ip="$(echo "${ip_full}"   | sed -En "s/^[^${si6}/]*([${si6}]*)(\/([0-9]*)|[^/]?).*$/\1/p")"
    local mask="$(echo "${ip_full}" | sed -En "s/^[^${si6}/]*([${si6}]*)(\/([0-9]*)|[^/]?).*$/\3/p")"
    if ! check_ipv6_addr "${ip}" > /dev/null; then
        if [ "${flag_use_def}" = "1" ]; then
            local ip="${2}"
        else
            local ip=""
        fi
    fi
    if ! check_ipv6_mask "${mask}"; then
        if [ "${flag_use_def}" = "1" ]; then
            local mask="${3}"
        else
            local mask=""
        fi
    fi
    # debug "ip=${ip}; mask=${mask}"
    # debug "get_ip_mask_6 END =================================="
    printf "%s" "ip=${ip}; mask=${mask}"
}

# Проверить валидность адреса и маски ipv4. Адрес должен быть в формате <addIPv4>/<maskIPv4>
# Подстановок адреса и маски по-умолчанию нет.
# shellcheck disable=SC2329
check_ip_addr_mask_4() {
    local res="$(get_ip_mask_4 "$1")"
    # res - строка 'ip=addrIPv4 mask=maskIPv4'
    local addr="$(echo "${res}" | sed -En 's/^.*ip\s*=\s*([0-9.]+).*$/\1/p')"
    local mask="$(echo "${res}" | sed -En 's/^.*mask\s*=\s*([0-9]+).*$/\1/p')"
    debug "check_ip_addr_mask_4 addr: ${addr}"
    debug "check_ip_addr_mask_4 mask: ${mask}"
    # проверить на валидность адрес и маску
    if check_ipv4_addr "${addr}" > /dev/null && check_ipv4_mask "${mask}" > /dev/null; then
        return 0
    else
        return 1
    fi
}

# Проверить валидность адреса и маски ipv6. Адрес должен быть в формате <addIPv6>/<maskIPv6>
# Подстановок адреса и маски по-умолчанию нет.
# shellcheck disable=SC2329
check_ip_addr_mask_6() {
    local res="$(get_ip_mask_6 "$1")"
    # res - строка 'ip=addrIPv6 mask=maskIPv6'
    local addr="$(echo "${res}" | sed -En 's/^.*ip\s*=\s*([0-9a-fA-F:]+).*$/\1/p')"
    local mask="$(echo "${res}" | sed -En 's/^.*mask\s*=\s*([0-9]+).*$/\1/p')"
    debug "check_ip_addr_mask_6 addr: ${addr}"
    debug "check_ip_addr_mask_6 mask: ${mask}"
    # проверить на валидность адрес и маску
    if check_ipv6_addr "${addr}" > /dev/null && check_ipv6_mask "${mask}" > /dev/null; then
        return 0
    else
        return 1
    fi
}

# Проверить валидность ip-адреса ipv4 и вернуть его.
# Параметры как и в get_ip_mask_4
# Возвращает ip адрес v4:
#   код возврата =0 и строку 'addr_ipv4', если адрес валидный
#   код возврата =1 и строку (пустую) '', если адрес НЕ валидный
# shellcheck disable=SC2329
check_get_ip_addr_4() {
    local res="$(get_ip_mask_4 "$@")"
    # res - строка 'ip=addrIPv4 mask=maskIPv4'
    local addr="$(echo "${res}" | sed -En 's/^.*ip\s*=\s*([0-9.]+).*$/\1/p')"
    # проверить на валидность адрес
    if check_ipv4_addr "${addr}" > /dev/null; then
        printf "%s" "${addr}"
        return 0
    else
        printf "%s" ""
        return 1
    fi
}

# Проверить валидность ip-адреса ipv6 и вернуть его.
# Параметры как и в get_ip_mask_6
# Возвращает ip адрес v6:
#   код возврата =0 и строку 'addr_ipv6', если адрес валидный
#   код возврата =1 и строку (пустую) '', если адрес НЕ валидный
check_get_ip_addr_6() {
    local res="$(get_ip_mask_6 "$@")"
    # res - строка 'ip=addrIPv6 mask=maskIPv6'
    local addr="$(echo "${res}" | sed -En 's/^.*ip\s*=\s*([0-9a-fA-F:]+).*$/\1/p')"
    debug "check_get_ip_addr_6 addr: ${addr}"
    # проверить на валидность адрес
    if check_ipv6_addr "${addr}" > /dev/null; then
        printf "%s" "${addr}"
        return 0
    else
        printf "%s" ""
        return 1
    fi
}

# Проверить валидность маски ipv4 и вернуть ее.
# Параметры как и в get_ip_mask_4
# Возвращает маску v4:
#   код возврата =0 и строку 'mask' (число 0..32), если маска валидная
#   код возврата =1 и строку (пустую) '', если маска НЕ валидная
# shellcheck disable=SC2329
check_get_ip_mask_4() {
    local res="$(get_ip_mask_4 "$@")"
    # res - строка 'ip=addrIPv6 mask=maskIPv6'
    local mask="$(echo "${res}" | sed -En 's/^.*mask\s*=\s*([0-9]+).*$/\1/p')"
    debug "check_get_ip_mask_4 mask: ${mask}"
    # проверить на валидность маску
    if check_ipv4_mask "${mask}" > /dev/null; then
        printf "%s" "${mask}"
        return 0
    else
        printf "%s" ""
        return 1
    fi
}

# Проверить валидность маски ipv6 и вернуть ее.
# Параметры как и в get_ip_mask_6
# Возвращает маску v6:
#   код возврата =0 и строку 'mask' (число 0..128), если маска валидная
#   код возврата =1 и строку (пустую) '', если маска НЕ валидная
# shellcheck disable=SC2329
check_get_ip_mask_6() {
    local res="$(get_ip_mask_6 "$@")"
    # res - строка 'ip=addrIPv6 mask=maskIPv6'
    local mask="$(echo "${res}" | sed -En 's/^.*mask\s*=\s*([0-9]+).*$/\1/p')"
    debug "check_get_ip_mask_6 mask: ${mask}"
    # проверить на валидность маску
    if check_ipv6_mask "${mask}" > /dev/null; then
        printf "%s" "${mask}"
        return 0
    else
        printf "%s" ""
        return 1
    fi
}

# Выводит строки "Директива = Значение" для секции [Interface]
# $1 -  режим:
#           "server" (берем только AWG_<dir>)
#       или "client" (учитываем переопределение через ARG_AWG_<dir>),
#       или "config", для записи в --config файл параметров обфускации.
#       аргумент $2 игнорируется, берется ALL_AWG_DIRECTIVES
#       или 'params', для записи в --params файл параметров обфускации.
#       аргумент $2 игнорируется, берется ALL_AWG_DIRECTIVES
# $2..$N - список директив (например, $NAME_PARAMS_OBFUSCATION_COMMON)
_print_awg_params() {
    local _mode="$1"
    case "${_mode}" in
        server|client|config|params) ;;
        *)
            warn "Неверное значение параметра mode: '${_mode}'." "Параметры обфускации для протокола AmneziaWG не будут записаны."
            printf '%s' "# Параметры обфускации для протокола AmneziaWG проигнорированы. Задан неверный режим(mode): ${_mode}"
            return 1
            ;;
    esac
    shift
    if [ "${_mode}" = "config" ] || [ "${_mode}" = "params" ] || [ $# -eq 0 ]; then
        set -f
        # shellcheck disable=SC2086
        set -- $ALL_AWG_DIRECTIVES
        set +f
    fi

    local _dir _var _val _cur_val _def_val _inst_val _esc_val
    for _dir in "$@"; do
        _var="AWG_${_dir}"
        eval "_cur_val=\${${_var}:-}"
        case "${_mode}" in
            "server")
                _val="${_cur_val}"
                if [ -n "${_val}" ]; then
                    printf "%s = %s\n" "${_dir}" "${_val}"
                fi
                ;;
            "client")
                _val="$(get_item_str "$(get_value_hand_param "${_var}")" "${_var}")"
                if str_in_strings "${_dir}" "${NAME_PARAMS_OBFUSCATION_COMMON}" >/dev/null; then
                    if [ "${_val}" != "${_cur_val}" ]; then
                        warn "Параметр '${_var}' должен совпадать с сервером. Переопределение для клиента проигнорировано."
                    fi
                    _val="${_cur_val}"
                fi
                if [ -n "${_val}" ]; then
                    printf "%s = %s\n" "${_dir}" "${_val}"
                fi
                ;;
            "config")
                # Приоритет в порядке убывания:
                #   1) аргумент --option "AWG_name=value";
                #       если аргумент задан пустым (AWG_name=''),
                #       он полностью очищает значение параметра обфускации
                #   2) переменная DEF_name;
                eval "_def_val=\${DEF_${_var}:-}"
                if [ "${_var}" = "AWG_HeaderProtectionKey" ] && [ -z "${_def_val}" ]; then
                    _def_val="@@GENKEY@@"
                fi
                _val="$(get_item_str "$(get_value_hand_param "${_var}" "${_def_val}")" "${_var}")"
                if [ "${_val}" = "@@GENKEY@@" ]; then
                    local _key_tool
                    if _key_tool="$(_get_key_tool)"; then
                        _val="$(pipe_dry_run_ignore=1 pipe_verbose=0 pipe_secret=0 pipe_secret_result=1 pipe_str_hidden="$HIDDEN_STR" exec_pipe_with_result '$1 $2' "${_key_tool}" "genkey")"
                    else
                        _val=""
                    fi
                fi
                _esc_val="$(_escape_sq "${_val}")"
                printf "INST_%s='%s'\n" "${_var}" "${_esc_val}"
                ;;
            "params")
                # Приоритет в порядке убывания:
                #   1) аргумент --option "AWG_name=value";
                #       если аргумент задан пустым (AWG_name=''),
                #       он полностью очищает значение параметра обфускации
                #   2) переменная INCT_name;
                #   3) переменная DEF_name;
                eval "_def_val=\${DEF_${_var}:-}"
                eval "_inst_val=\${INST_${_var}-\${_def_val}}"
                if [ "${_var}" = "AWG_HeaderProtectionKey" ] && [ -z "${_inst_val}" ]; then
                    _inst_val="@@GENKEY@@"
                fi
                _val="$(get_item_str "$(get_value_hand_param "${_var}" "${_inst_val}")" "${_var}")"
                if [ "${_val}" = "@@GENKEY@@" ]; then
                    local _key_tool
                    if _key_tool="$(_get_key_tool)"; then
                        _val="$(pipe_dry_run_ignore=1 pipe_verbose=0 pipe_secret=0 pipe_secret_result=1 pipe_str_hidden="$HIDDEN_STR" exec_pipe_with_result '$1 $2' "${_key_tool}" "genkey")"
                    else
                        _val=""
                    fi
                fi
                _esc_val="$(_escape_sq "${_val}")"
                printf "%s='%s'\n" "${_var}" "${_esc_val}"
                ;;
        esac
    done
    return 0
}

wg_prepare_file_config() {
    debug "wg_prepare_file_config BEGIN ========================"
    # публичный интерфейс сервера
    INST_SERVER_PUB_NIC=$(ip route | grep default | sed -E 's/.*\sdev\s*([a-zA-Z0-9]*)\s.*/\1/')
    # INST_SERVER_PUB_NIC=$(_question "Внешний интерфейс" "${INST_SERVER_PUB_NIC}")
    local s_config="INST_SERVER_PUB_NIC='$(_escape_sq "${INST_SERVER_PUB_NIC}")'"
    # публичный адрес сервера
    INST_SERVER_PUB_IP=$(ip -4 addr show "$INST_SERVER_PUB_NIC" | sed -nE 's|^.*\sinet\s([^/]*)/.*\sscope global.*$|\1|p') # | awk '{print $1}' | head -1)
    if [ -z "${INST_SERVER_PUB_IP}" ]; then
        INST_SERVER_PUB_IP=$(ip -6 addr show "$INST_SERVER_PUB_NIC" | sed -nE 's|^.*\sinet6\s([^/]*)/.*\sscope global.*$|\1|p')
    fi
    s_config="$(printf "%s\n%s" "${s_config}" "INST_SERVER_PUB_IP='$(_escape_sq "${INST_SERVER_PUB_IP}")'")"
    # WIREGUARD interface NIC. INST_SERVER_WG_NIC загружена из файла --config, и затем переопределана аргументом --wg-nic (если он передан скрипту)
    s_config="$(printf "%s\n%s" "${s_config}" "INST_SERVER_WG_NIC='$(_escape_sq "${INST_SERVER_WG_NIC:=${DEF_SERVER_WG_NIC}}")'")"
    # WIREGUARD SERVER IPv4/MASK.
    # INST_SERVER_WG_IPV4 загружена из файла --config, и затем переопределана аргументом --ip4 (если он передан скрипту)
    # INST_SERVER_WG_IPV4_MASK загружена из файла --config, и затем переопределана аргументом --ip4 (если он передан скрипту)
    local inst_srv_ipv4="${INST_SERVER_WG_IPV4:=${DEF_SERVER_WG_IPV4}}/${INST_SERVER_WG_IPV4_MASK:=${DEF_SERVER_WG_IPV4_MASK}}"
    s_config="$(printf "%s\n%s" "${s_config}" "INST_SERVER_WG_IPV4='$(_escape_sq "${inst_srv_ipv4}")'")"
    # WIREGUARD SERVER IPv6/MASK
    # INST_SERVER_WG_IPV6 загружена из файла --config, и затем переопределена аргументом --ip6 (если он передан скрипту)
    # INST_SERVER_WG_IPV6_MASK загружена из файла --config, и затем переопределена аргументом --ip6 (если он передан скрипту)
    local _ip6="$(get_item_str "$(get_value_hand_param 'SERVER_WG_IPV6' "${DEF_SERVER_WG_IPV6}")" 'SERVER_WG_IPV6')"
    local _ip6_m="$(get_item_str "$(get_value_hand_param 'SERVER_WG_IPV6_MASK' "${DEF_SERVER_WG_IPV6_MASK}")" 'SERVER_WG_IPV6_MASK')"
    #if [ -n "${_ip6//[^[:space:]]+/x}" ]; then
    if [ -n "${_ip6}" ] && [ -n "${_ip6_m}" ]; then
        _ip6="${_ip6}/$_ip6_m";
    else
        _ip6=""
    fi
    s_config="$(printf "%s\n%s" "${s_config}" "INST_SERVER_WG_IPV6='$(_escape_sq "${_ip6}")'")"
    # SERVER_PORT
    # INST_SERVER_PORT может быть определан аргументом --option SERVER_PORT=<value>, если не передали этот аргумент,
    # то берется случайное число из диапазона 49152-65535
    RANDOM_PORT=$(shuf -i49152-65535 -n1)
    s_config="$(printf "%s\n%s" "${s_config}" "INST_$(get_value_hand_param 'SERVER_PORT' "$RANDOM_PORT")")"
    # INST_SERVER_PORT=${ARG_SERVER_PORT:-$RANDOM_PORT}"
    # PRIVATE and PUBLIC KEY SERVER
    # INST_SERVER_PRIV_KEY
    # 1) высший приоритет: определяется аргументом --option SERVER_PRIV_KEY=<value>
    # 2) за ним берется из конфига, если он не пуст, то берем его
    # 3) если оба пусты, то сгенерировать
    # if [ -n "$ARG_SERVER_PRIV_KEY" ]; then
    #     # INST_SERVER_PRIV_KEY="$ARG_SERVER_PRIV_KEY"
    #     INST_SERVER_PRIV_KEY="$(get_item_str "$(get_value_hand_param 'SERVER_PRIV_KEY')" 'SERVER_PRIV_KEY')"
    # fi
    # WIREGUARD(AMNEZIAWG) SERVER PRIVATE KEY
    INST_SERVER_PRIV_KEY="$(get_item_str "$(get_value_hand_param 'SERVER_PRIV_KEY')" 'SERVER_PRIV_KEY')"
    local _key_tool=""
    _key_tool="$(_get_key_tool)" || _key_tool=""
    if [ -z "$INST_SERVER_PRIV_KEY" ]; then
        if [ -n "${_key_tool}" ]; then
            local _priv_key="$(pipe_dry_run_ignore=1 pipe_verbose=1 pipe_secret=0 pipe_secret_result=1 pipe_str_hidden="$HIDDEN_STR" exec_pipe_with_result '$1 $2' "${_key_tool}" "genkey")"
        else
            local _priv_key=""
        fi
    else
        local _priv_key="$INST_SERVER_PRIV_KEY"
    fi
    _esc_val="$(_escape_sq "${_priv_key}")"
    s_config="$(printf "%s\n%s" "${s_config}" "INST_SERVER_PRIV_KEY='${_esc_val}'")"
    # WIREGUARD(AMNEZIAWG) SERVER PUBLIC KEY
    local _pub_key=''
    if [ -n "${_priv_key}" ] && [ -n "${_key_tool}" ]; then
        local _pub_key="$(pipe_dry_run_ignore=1 pipe_verbose=1 pipe_secret=1 pipe_secret_result=1 pipe_str_hidden="$HIDDEN_STR" exec_pipe_with_result 'printf "%s" "$1" | $2 pubkey' "${_priv_key}" "${_key_tool}")"
    fi    
    _esc_val="$(_escape_sq "${_pub_key}")"
    s_config="$(printf "%s\n%s" "${s_config}" "INST_SERVER_PUB_KEY='${_esc_val}'")"
    # FIRST DNS FOR CLIENT 
    s_config="$(printf "%s\n%s" "${s_config}" "INST_CLIENT_DNS='$(_escape_sq "${dns_list:=${DEF_CLIENT_DNS}}")'")"
    # Разрешенные адреса для клиента
    s_config="$(printf "%s\n%s" "${s_config}" "INST_ALLOWED_IPS='$(_escape_sq "${client_allowed_ips:=${DEF_ALLOWED_IPS}}")'")"
    # CLIENT_MTU: пишем в --config ТОЛЬКО если задан (-m или --option CLIENT_MTU или DEF_CLIENT_MTU)
    # $client_mtu_arg вычисляется и валидируется в main()
    if [ -n "${client_mtu_arg}" ]; then
        # хотя $client_mtu_arg вычислен и провалидирован, лишняя валидация не помешает.
        local _valid_mtu
        if _valid_mtu="$(_validate_mtu "${client_mtu_arg}")"; then
            s_config="$(printf "%s\n%s" "${s_config}" "INST_CLIENT_MTU=${_valid_mtu}")"
        fi
    fi
    # Параметры обфускации AWG (приоритет: 1) --option AWG_<NAME> -> 2) DEF_AWG_<NAME>)
    if [ "${name_service}" = "awg" ]; then
        s_config="$(printf "%s\n%s" "${s_config}" "$(_print_awg_params 'config')")"
    fi
    # shellcheck disable=SC2154
    printf "%s\n" "$s_config" > "${file_config}"
    pipe_verbose=1 exec_pipe 'chmod 0600 "$1"' "${file_config}"
    # Вывод конфигурационного файда в режиме debug
    [ "$is_debug" -ne "0" ] && {
        cat "${file_config}" | while read -r line; do
            if printf "%s" "${line}"  | grep -E -q 'SERVER_PRIV_KEY|SERVER_PUB_KEY|HeaderProtectionKey' >/dev/null 2>&1; then
                # вывод параметров с секретом
                secret_after_equal=1 debug "$line"
            else
                # вывод параметров без секрета
                debug "$line"
            fi
        done
    }
    debug "wg_prepare_file_config END  =========================="
}

inst_iptables(){
    debug "inst_iptables BEGIN"
    local frf="${1}"
    local result=1
    debug "frf: ${frf}"
    debug "FILE_CONF_WG: ${FILE_CONF_WG}"
    if [ -z "${frf}" ]; then
        err "Не определен файл с правилами для firewall"
        err "Настройте firewall вручную"
    else
        if [ -f "${frf}" ]; then
            # есть файл с правилами для iptables
            # копируем файл-шаблон в каталог WIREGUARD
            local script_rules="$(realpath -m "$(_join_path "${path_wg}" "apply_rules.sh")")"
            # shellcheck disable=SC2154
            local _fp="$(realpath -m "${file_params}")"
            # shellcheck disable=SC2154
            local _fhp="$(realpath -m "${file_hand_params}")"
            debug "script_rules: ${script_rules}"
            cp "${frf}" "${script_rules}"
            # настроить переменные
            # удалить строки до первого ШЕБАНГА и удалить все остальные ШЕБАНГИ в файле
            sed -i -En '/^#!/{:a; p; n; ba}' "${script_rules}" && sed -i '2,${/#!/d}' "${script_rules}"
            # добавить строку подключения файла с параметрами установки и доп.параметрами
            sed -i -E "1a# dir_conf путь куда собираются файлы конфигурации и скрипт для firewall" "${script_rules}"
            sed -i -E "2adir_conf=\"$(realpath -m "${path_wg}")\"" "${script_rules}"
            sed -i -E "3a# files_conf используется только для вывода в тексте ошибки" "${script_rules}"
            sed -i -E "4afiles_conf=\"${_fp} ${_fhp}\"" "${script_rules}"
            sed -i -E "5a_fp=\"${_fp}\"" "${script_rules}"
            sed -i -E "6a_fhp=\"${_fhp}\"" "${script_rules}"
            sed -i -E "7aif [ -f \"\${_fp}\" \]\;  then \. \"\${_fp}\"\;  fi" "${script_rules}"
            sed -i -E "8aif [ -f \"\${_fhp}\" \]\; then \. \"\${_fhp}\"\; fi" "${script_rules}"

            printf "PostUp=${script_rules} add\n" >> "${FILE_CONF_WG}"
            printf "PostDown=${script_rules} delete\n" >> "${FILE_CONF_WG}"
            # chmod +x "${script_rules}"
            pipe_verbose=1 exec_pipe 'chmod +x "$1"' "${script_rules}"
            local result=0
        else
            # нет файла с правилами для iptables
            err "Не определен файл с правилами для firewall"
            err "Настройте firewall вручную"
        fi
    fi
    debug "inst_iptables END"
    # shellcheck disable=SC2086
    return $result
}

inst_nftables(){
    debug "inst_nftables BEGIN"
    err "Пока не реализована работа с nftables"
    err "Настройте firewall вручную"
    debug "inst_nftables END"
}

wg_install() {
    debug "wg_install BEGIN ============================================"
    debug "file_config: ${file_config}"
    debug "pwd: $(pwd)"
    # публичный интерфейс сервера
    if [ -z "${INST_SERVER_PUB_NIC}" ]; then
        # grep default | sed -E 's/.*\sdev\s*([^\s]*).*/\1/'
        # sed -E 's/.*\sdev\s*([a-zA-Z0-9]*)\s.*/\1/'
        INST_SERVER_PUB_NIC=$(ip route | grep default | sed -E 's/.*\sdev\s*([a-zA-Z0-9]*)\s.*/\1/')
        INST_SERVER_PUB_NIC=$(_question "Внешний интерфейс" "${INST_SERVER_PUB_NIC}")
    fi
    if [ -z "${INST_SERVER_PUB_NIC}" ]
    then
        err "В файле ${file_config} или при вводе не указан внешний сетевой интерфейс";
        exit 1
    fi
    if ! ip link show "${INST_SERVER_PUB_NIC}" > /dev/null 2>&1; then
        err "В файле ${file_config} или при вводе указан неверный внешний сетевой интерфейс ${INST_SERVER_PUB_NIC}";
        exit 1
    fi
    # публичный адрес сервера
    # 1. Взять из вывода ip -4 addr show
    # 2. Если пустой вывод, то нет IPv4. Поэтому берем IPv6 вывод из ip -6 addr show
    # 3. _ip_dev_pub_ - это адрес IPv4 или IPv6
    if [ -z "${INST_SERVER_PUB_IP}" ]; then
        local _ip_dev_pub_="$(ip -4 addr show "${INST_SERVER_PUB_NIC}" | sed -nE 's/^.*\sinet\s([^/]*)\/.*\sscope global.*$/\1/p' | awk '{print $1}' | head -1)"
        if [ -z "${_ip_dev_pub_}" ]; then
            local _ip_dev_pub_="$(ip -6 addr show "${INST_SERVER_PUB_NIC}" | sed -nE 's|^.*\sinet6\s([^/]*)/.*\sscope global.*$|\1|p' | awk '{print $1}' | head -1)"
        fi
        title_quest="Публичный IPv4 или IPv6 сервера"
        INST_SERVER_PUB_IP=$(_question "${title_quest}" "${_ip_dev_pub_}")
    fi
    if [ -z "${INST_SERVER_PUB_IP}" ] ||
        (
            ! (check_get_ip_addr_4 "${INST_SERVER_PUB_IP}" > /dev/null || check_get_ip_addr_6 "${INST_SERVER_PUB_IP}" > /dev/null)
        )
    then
        err "В файле ${file_config} или при вводе указан не верный внешний IP адрес ${INST_SERVER_PUB_IP}";
        exit 1
    fi
    # имя интерфейса сервера WIREGUARD. REQUIRED
    if [ -z "${INST_SERVER_WG_NIC}" ]; then
        INST_SERVER_WG_NIC=$(_question "ОБЯЗАТЕЛЬНО! Имя интерфейса сервера wireguard" "${DEF_SERVER_WG_NIC}" "1")
    fi
    if [ -z "${INST_SERVER_WG_NIC}" ]; then
        INST_SERVER_WG_NIC="${DEF_SERVER_WG_NIC}"
    fi
    # IPv4 и маска интерфейса сервера WIREGUARD
    local _IP_="${INST_SERVER_WG_IPV4}"
    if [ -n "${ipv4}" ]; then
        local _IP_="${ipv4}"
    fi
    if [ -z "${_IP_}" ]; then
        local _IP_="$(_question "ОБЯЗАТЕЛЬНО! IPv4 адрес интерфейса сервера wireguard" "${DEF_SERVER_WG_IPV4}/${DEF_SERVER_WG_IPV4_MASK}" "1")"
    fi
    INST_SERVER_WG_IPV4="${_IP_}"
    local ipv4_mask="$(get_ip_mask_4 "${INST_SERVER_WG_IPV4}" "${DEF_SERVER_WG_IPV4}" "${DEF_SERVER_WG_IPV4_MASK}" "1")"
    local is_digit="$(echo "${ipv4_mask}" | sed -En '/^.*[0-9./].*$/p')"
    if [ -n "${ipv4_mask}" ] && [ -n "${is_digit}" ]; then
        # есть IPv4
        INST_SERVER_WG_IPV4=$(echo "${ipv4_mask}" | sed -En 's/^.*ip\s*=\s*([0-9.]+).*$/\1/p')
        INST_SERVER_WG_IPV4_MASK=$(echo "${ipv4_mask}" | sed -En 's/^.*mask\s*=\s*([0-9]+).*$/\1/p')
    fi
    # IPv6 и маска интерфейса сервера WIREGUARD
    if [ "${use_ipv6}" != "0" ]; then
        local _IP_="${INST_SERVER_WG_IPV6}"
        if [ -n "${ipv6}" ]; then
            local _IP_="${ipv6}"
        fi
        if [ -z "${_IP_}" ]; then
            local _IP_="$(_question "ОБЯЗАТЕЛЬНО! IPv6 адреса интерфейса сервера wireguard" "${DEF_SERVER_WG_IPV6}/${DEF_SERVER_WG_IPV6_MASK}" "1")"
        fi
        INST_SERVER_WG_IPV6="${_IP_}"
        local ipv6_mask="$(get_ip_mask_6 "${INST_SERVER_WG_IPV6}" "${DEF_SERVER_WG_IPV6}" "${DEF_SERVER_WG_IPV6_MASK}" "1")"
        local is_digit="$(echo "${ipv6_mask}" | sed -En '/^.*[0-9a-fA-F:].*$/p')"
        if [ -n "${ipv6_mask}" ] && [ -n "${is_digit}" ]; then
            # есть ipv6
            INST_SERVER_WG_IPV6="$(echo "${ipv6_mask}" | sed -En 's/^.*ip\s*=\s*([0-9a-fA-F:]+).*$/\1/p')"
            INST_SERVER_WG_IPV6_MASK="$(echo "${ipv6_mask}" | sed -En 's/^.*mask\s*=\s*([0-9]+).*$/\1/p')"
        fi
    else
        INST_SERVER_WG_IPV6=''
        INST_SERVER_WG_IPV6_MASK=''
    fi
    # порт сервера WIREGUARD
    if [ -z "${INST_SERVER_PORT}" ]; then
        INST_SERVER_PORT=$(_question "Порт сервера wireguard" "${DEF_SERVER_PORT}")
    fi
    # Private key сервера
    # INST_SERVER_PRIV_KEY=<wireguard private key>
    # Public key сервера
    # INST_SERVER_PUB_KEY=<wireguard public key>
    # DNS первый для клиента
    if [ -z "${INST_CLIENT_DNS}" ]; then
        INST_CLIENT_DNS=$(_question "Первый DNS для клиентов" "${DEF_CLIENT_DNS}")
    fi
    # Разрешенные адреса для клиента
    # INST_ALLOWED_IPS=allowed address
    if [ -z "${INST_ALLOWED_IPS}" ]; then
        INST_ALLOWED_IPS=$(_question "Разрешенные адреса для сервера WG" "${DEF_ALLOWED_IPS}")
    fi
    # отладка подготовленных данных
    debug "INST_SERVER_PUB_NIC: ${INST_SERVER_PUB_NIC}"
    debug "INST_SERVER_PUB_IP: ${INST_SERVER_PUB_IP}"
    debug "INST_SERVER_WG_NIC: ${INST_SERVER_WG_NIC}"
    debug "INST_SERVER_WG_IPV4: ${INST_SERVER_WG_IPV4}"
    debug "INST_SERVER_WG_IPV4_MASK: ${INST_SERVER_WG_IPV4_MASK}"
    debug "INST_SERVER_WG_IPV6: ${INST_SERVER_WG_IPV6}"
    debug "INST_SERVER_WG_IPV6_MASK: ${INST_SERVER_WG_IPV6_MASK}"
    debug "INST_SERVER_PORT: ${INST_SERVER_PORT}"
    if [ -z "${INST_SERVER_PRIV_KEY}" ]; then
        debug "INST_SERVER_PRIV_KEY:"
    else
        debug "INST_SERVER_PRIV_KEY: INST_SERVER_PRIV_KEY"
    fi
    if [ -z "${INST_SERVER_PUB_KEY}" ]; then
        debug "INST_SERVER_PUB_KEY:"
    else
        debug "INST_SERVER_PUB_KEY: INST_SERVER_PUB_KEY"
    fi
    debug "INST_CLIENT_DNS: ${INST_CLIENT_DNS}"
    debug "INST_ALLOWED_IPS: ${INST_ALLOWED_IPS}"

    # TODO удлить после тестов
    # # установка WIREGUARD
    # # shellcheck disable=SC2235
    # if [ "${OS}" = 'ubuntu' ] || ([ "${OS}" = 'debian' ] && [ "${VERSION_ID}" -gt "10" ]); then
    #     if [ "${name_service}" = "awg" ]; then
    #         local _arch
    #         _arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
    #         install_packages "linux-headers-$(uname -r)" "linux-headers-${_arch}" dkms amneziawg amneziawg-tools iptables nftables systemd-resolved qrencode ipcalc
    #         _rebuild_awg_dkms
    #     else
    #         install_packages wireguard iptables nftables systemd-resolved qrencode ipcalc
    #     fi
    # elif [ "${OS}" = 'alpine' ]; then
    #     install_packages wireguard-tools iptables libqrencode-tools ipcalc
    #     # TODO Разобраться с DNS в Alpine linux. Пока в Alpine чистый список DNS для интерфейса сервера
    #     # INST_CLIENT_DNS=
    # fi

    # установка WIREGUARD / AMNEZIAWG
    # shellcheck disable=SC2235
    if [ "${OS}" = 'ubuntu' ]; then
        if [ "${name_service}" = "awg" ]; then
            local _arch
            _arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
            install_packages "linux-headers-$(uname -r)" "linux-headers-${_arch}" dkms amneziawg amneziawg-tools iptables nftables systemd-resolved qrencode ipcalc
            _rebuild_awg_dkms
        else
            install_packages wireguard iptables nftables systemd-resolved qrencode ipcalc
        fi
    elif [ "${OS}" = 'debian' ] && [ "${VERSION_ID}" -gt "10" ]; then
        if [ "${name_service}" = "awg" ]; then
            warn "Автоматическая установка пакетов AmneziaWG на Debian пропущена."
            warn "Для установки модуля ядра и утилит AmneziaWG воспользуйтесь скриптом автоустановки от bivlked."
            # Ставим wireguard-tools (для генерации ключей через wg) и общие зависимости
            install_packages wireguard-tools iptables nftables systemd-resolved qrencode ipcalc
        else
            install_packages wireguard iptables nftables systemd-resolved qrencode ipcalc
        fi
    elif [ "${OS}" = 'alpine' ]; then
        if [ "${name_service}" = "awg" ]; then
            warn "Автоматическая установка пакетов AmneziaWG на Alpine Linux пропущена."
            warn "Для установки AmneziaWG воспользуйтесь скриптом автоустановки от bivlked."
        fi
        install_packages wireguard-tools iptables libqrencode-tools ipcalc
        # TODO Разобраться с DNS в Alpine linux. Пока в Alpine чистый список DNS для интерфейса сервера
        # INST_CLIENT_DNS=
    fi

    # Проверить что WireGuard установлен
    # local is_wg_install="$(command -v "$name_service")"
    local _key_tool="$(_get_key_tool)" || _key_tool=""
    if [ -z "${_key_tool}" ]; then
        if [ -z "${dry_run}" ] || [ "${dry_run}" -eq "0" ]; then
            err "WireGuard (AmneziaWG) не установлен. Отсутствует команда '${name_service}'."
            err "Проверьте вывод программы установки на наличие ошибок."
            return 1
        else
            warn "WireGuard (AmneziaWG) не установлен. Отсутствует команда '${name_service}'."
            warn "Проверьте вывод программы установки на наличие ошибок."
            warn "В режиме dry-run программа продолжает работу."
        fi
    fi
    # Создать приватный ключ, если его нет. Иначе взять из файла --params
    if [ -z "$INST_SERVER_PRIV_KEY" ]; then
        if [ -n "${_key_tool}" ]; then
            INST_SERVER_PRIV_KEY="$(pipe_dry_run_ignore=1 pipe_verbose=1 pipe_secret=0 pipe_secret_result=1 pipe_str_hidden="$HIDDEN_STR" exec_pipe_with_result '$1 $2' "${_key_tool}" "genkey")" || INST_SERVER_PRIV_KEY=""
        else
            # вдруг переменная не определена, делаем ее пустой строкой
            INST_SERVER_PRIV_KEY=""
        fi
    fi
    # Создать публичный ключ из $_priv_key
    if [ -z "${INST_SERVER_PRIV_KEY}" ]; then
        if [ -z "${dry_run}" ] || [ "${dry_run}" -eq "0" ]; then
            err "WireGuard (AmneziaWG) не установлен. Отсутствует команда '${name_service}'."
            err "Проверьте вывод программы установки на наличие ошибок."
            return 1
        else
            warn "WireGuard (AmneziaWG) не установлен. Отсутствует команда '${name_service}'."
            warn "Проверьте вывод программы установки на наличие ошибок."
            warn "В режиме dry-run программа продолжает работу."
        fi
        INST_SERVER_PUB_KEY=""
    else
        INST_SERVER_PUB_KEY="$(pipe_dry_run_ignore=1 pipe_verbose=1 pipe_secret=1 pipe_secret_result=1 pipe_str_hidden="$HIDDEN_STR" exec_pipe_with_result 'printf "%s" "$1" | $2 pubkey' "${INST_SERVER_PRIV_KEY}" "${_key_tool}")" || INST_SERVER_PUB_KEY=""
        if [ -z "${INST_SERVER_PUB_KEY}" ]; then
            if [ -z "${dry_run}" ] || [ "${dry_run}" -eq "0" ]; then
                err "Не удалось вычислить публичный ключ сервера (INST_SERVER_PUB_KEY)."
                return 1
            else
                warn "Публичный ключ сервера пуст. В режиме dry-run программа продолжает работу."
            fi
        fi
    fi
    # Приоритет MTU при установке: 1) -m -> 2) --option CLIENT_MTU -> 3) INST_CLIENT_MTU из --config -> 4) DEF_CLIENT_MTU (unset)
    # $client_mtu_arg вычисляется в main()
    local _raw_inst_mtu="${client_mtu_arg:-${INST_CLIENT_MTU}}"
    local _valid_inst_mtu=""
    if [ -n "${_raw_inst_mtu}" ]; then
        _valid_inst_mtu="$(_validate_mtu "${_raw_inst_mtu}")" || _valid_inst_mtu=""
    fi
    # Сохранить параметры WireGuard в $file_params
    {
        printf "SERVER_PUB_NIC='%s'\n" "$(_escape_sq "${INST_SERVER_PUB_NIC}")"
        printf "SERVER_PUB_IP='%s'\n"  "$(_escape_sq "${INST_SERVER_PUB_IP}")"
        printf "SERVER_WG_NIC='%s'\n"  "$(_escape_sq "${INST_SERVER_WG_NIC}")"
        printf "SERVER_WG_IPV4='%s'\n" "$(_escape_sq "${INST_SERVER_WG_IPV4}")"
        printf "SERVER_WG_IPV4_MASK='%s'\n" "$(_escape_sq "${INST_SERVER_WG_IPV4_MASK}")"
        printf "SERVER_WG_IPV6='%s'\n" "$(_escape_sq "${INST_SERVER_WG_IPV6}")"
        printf "SERVER_WG_IPV6_MASK='%s'\n" "$(_escape_sq "${INST_SERVER_WG_IPV6_MASK}")"
        printf "SERVER_PORT='%s'\n" "$(_escape_sq "${INST_SERVER_PORT}")"
        printf "SERVER_PRIV_KEY='%s'\n" "$(_escape_sq "${INST_SERVER_PRIV_KEY}")"
        printf "SERVER_PUB_KEY='%s'\n"  "$(_escape_sq "${INST_SERVER_PUB_KEY}")"
        printf "CLIENT_DNS='%s'\n" "$(_escape_sq "${INST_CLIENT_DNS}")"
        printf "ALLOWED_IPS='%s'\n" "$(_escape_sq "${INST_ALLOWED_IPS}")"
        if [ -n "${_valid_inst_mtu}" ]; then
            printf "CLIENT_MTU='%s'\n" "$(_escape_sq "${_valid_inst_mtu}")"
        fi
        if [ "${name_service}" = "awg" ]; then
            printf "%s" "$(_print_awg_params 'params')"
        fi
        printf "\n"
    } > "${file_params}"
    # shellcheck source=/dev/null
    . "${file_params}"
    # shellcheck disable=SC2153
    # Вывод установочного файда в режиме debug
    [ "$is_debug" -ne "0" ] && {
        cat "${file_params}" | while read -r line; do
            if printf "%s" "${line}"  | grep -E -q 'SERVER_PRIV_KEY|SERVER_PUB_KEY|AWG_HeaderProtectionKey' >/dev/null 2>&1; then
                # вывод парметров с секретом
                secret_after_equal=1 debug "$line"
            else
                # вывод парметров без секрета
                debug "$line"
            fi
        done
    }
    # Настройка sysctl Включить форвардинг на сервере
    pipe_dry_run_ignore=0 pipe_verbose=1 exec_pipe 'printf "" > "$1"' "${file_sysctl}"
    pipe_dry_run_ignore=0 pipe_verbose=1 exec_pipe '[ -n "$1" ] && printf "%s\n" "$1" >> "$2"' "net.ipv4.ip_forward = 1" "${file_sysctl}"
    pipe_dry_run_ignore=0 pipe_verbose=1 exec_pipe '[ -n "$1" ] && printf "%s\n" "$1" >> "$2"' "net.ipv6.conf.all.forwarding = 1" "${file_sysctl}"
    
    # Файл конфигурации WIREGUARD
    FILE_CONF_WG="$(get_name_conf_file_wg "${SERVER_WG_NIC}")"
    printf "[Interface]\n" > "${FILE_CONF_WG}"
    local _addr_wg_serv=''
    if [ -n "${SERVER_WG_IPV4}" ]; then
        local _addr_wg_serv="${SERVER_WG_IPV4}/${SERVER_WG_IPV4_MASK}"
    fi
    if [ -n "${SERVER_WG_IPV6}" ]; then
        if [ -n "${_addr_wg_serv}" ]; then
            local _addr_wg_serv="${_addr_wg_serv},"
        fi
        local _addr_wg_serv="${_addr_wg_serv}${SERVER_WG_IPV6}/${SERVER_WG_IPV6_MASK}"
    fi
    {
        printf "Address = ${_addr_wg_serv}\n"
        printf "ListenPort = ${SERVER_PORT}\n"
        printf "PrivateKey = ${SERVER_PRIV_KEY}\n"
        if [ -n "${_valid_inst_mtu}" ]; then
            printf "MTU = %s\n" "${_valid_inst_mtu}"
        fi
        if [ "${name_service}" = "awg" ]; then
            # printf "#####\n"
            # shellcheck disable=SC2086
            printf "%s\n" "$(_print_awg_params 'server' ${NAME_PARAMS_OBFUSCATION_COMMON} Jc Jmin Jmax ContentPaddingAddition DisableCookies ${NAME_PARAMS_OBFUSCATION_LOCAL})"
        fi
    } >> "${FILE_CONF_WG}"
    # права на файл конфигурации
    pipe_verbose=1 exec_pipe 'chmod 0700 "$1"' "${path_wg}"
    pipe_verbose=1 exec_pipe 'chmod 0600 "$1"' "${FILE_CONF_WG}"
    pipe_verbose=1 exec_pipe 'chmod 0600 "$1"' "${file_params}"

    #Запуск сервиса Wireguard(AmneziasWG)
    # имя сервиса
    local _sys_srv
    _sys_srv="$(get_name_sys_service)"
    local _quick_bin="$(_get_name_quick_tool "$name_service")"
    debug \
        "_sys_srv: ${_sys_srv}" \
        "_quick_bin: ${_quick_bin}"
    #  Сделать доступным forwarding сетевых пакетов
    if [ "${OS}" = "alpine" ]; then
        pipe_verbose=1 exec_pipe 'sysctl -p /etc/sysctl.d/wg.conf'
        pipe_verbose=1 exec_pipe 'rc-update add sysctl'
        # pipe_verbose=1 exec_pipe 'ln -s $1 $2' "/etc/init.d/wg-quick" "/etc/init.d/${_sys_srv}"
        # pipe_verbose=1 exec_pipe 'rc-service $1 start' "${_sys_srv}"
        # pipe_verbose=1 exec_pipe 'rc-update add $1' "${_sys_srv}"
    else
        pipe_verbose=1 exec_pipe 'sysctl --system'
        # pipe_verbose=1 exec_pipe 'systemctl enable $1' "${_sys_srv}"
        # exec_pipe 'systemctl start "$1"' "${_sys_srv}"
    fi
    if ! command -v "${_quick_bin}" >/dev/null 2>&1; then
        warn "Утилита '${_quick_bin}' не найдена. Запуск и автозапуск сервиса '${_sys_srv}' пропущены."
        warn "После установки AmneziaWG (скриптом от bivlked) включите и запустите сервис вручную."
    else
        # Подготовить файл сервиса, сделать его стартуемым и запустить сервис
        if [ "${OS}" = "alpine" ]; then
            pipe_verbose=1 exec_pipe 'ln -s $1 $2' "/etc/init.d/wg-quick" "/etc/init.d/${_sys_srv}"
            pipe_verbose=1 exec_pipe 'rc-service $1 start' "${_sys_srv}"
            pipe_verbose=1 exec_pipe 'rc-update add $1' "${_sys_srv}"
        else
            pipe_verbose=1 exec_pipe 'systemctl enable $1' "${_sys_srv}"
            exec_pipe 'systemctl start "$1"' "${_sys_srv}"
        fi
    fi

    # файл hand_params, дополнительные параметры
    {
        # здесь можно переопределить переменные из params.conf
        printf "%s\n" "  ### SERVER_PORT переопределить переменную из params.conf"
        printf "%s\n" "#SERVER_PORT=51821"
        #
        printf "%s\n" "  ### Порт SSH"
        printf "%s\n" "  # SSH_PORT=22"
        printf "%s\n" "$(get_value_hand_param "SSH_PORT" "22")"
        printf "%s\n" "  ### Протокол клиента WIREGUARD"
        printf "%s\n" "  # WG_PROTO=udp"
        printf "%s\n" "$(get_value_hand_param "WG_PROTO" "udp")"
    } > "${file_hand_params}"
    local _net=""
    if command -v ipcalc > /dev/null; then
        if [ -n "${SERVER_WG_IPV4}" ] && [ -n "${SERVER_WG_IPV4_MASK}" ]; then 
            _net="WG_NET='$(ipcalc "${SERVER_WG_IPV4}/${SERVER_WG_IPV4_MASK}" | grep -e "^Network:" | sed -En "s/^Network:\s*([^ \t]*).*$/\1/p")'"
        fi
    else
        _net="$(get_value_hand_param "WG_NET" "")"
    fi
    {
        printf "%s\n" "  # CIDR ipv4 сети Wireguard"
        printf "%s\n" "  # WG_NET=172.26.26.0/24"
        printf "%s\n" "${_net}"
    } >> "${file_hand_params}"
    _net=""
    if command -v ipcalc > /dev/null; then
        local name_net=""
        if [ "${OS}" = 'alpine' ]; then
            name_net='Network:'
        elif [ "${OS}" = 'debian' ] || [ "${OS}" = 'ubuntu' ]; then
            name_net='Prefix:'
        fi
        if [ -n "${SERVER_WG_IPV6}" ] && [ -n "${SERVER_WG_IPV6_MASK}" ]; then 
            _net="WG_NET6='$(ipcalc "${SERVER_WG_IPV6}/${SERVER_WG_IPV6_MASK}" | grep -e "^${name_net}" | sed -En "s/^${name_net}\s*([^ \t]*).*$/\1/p")'"
        fi
    fi
    _net="${_net:-"$(get_value_hand_param "WG_NET6" "")"}"
    {
        printf "%s\n" "  # CIDR ipv6 сети Wireguard"
        printf "%s\n" "  # WG_NET6='fd00:1111::0000/64'"
        printf "%s\n" "${_net}"
        printf "%s\n" "  ### MAC адрес шлюза провайдера VPS"
        printf "%s\n" "  # PROVIDER_GW_MAC='08:05:e2:fa:07:f0'"
        printf "%s\n" "$(get_value_hand_param "PROVIDER_GW_MAC" "")"
        printf "%s\n" "  ### IP адрес шлюза провайдера VPS,"
        printf "%s\n" "  ### можно указать вручную, если он не определяется автоматически в процессе работы cкрипта"
        printf "%s\n" "  # PROVIDER_GW_IP='87.87.87.87'"
        printf "%s\n" "$(get_value_hand_param "PROVIDER_GW_IP" "")"
        printf "%s\n" "  ### параметр для файла nft.rules, используется для указания counter в правилах nftables"
        printf "%s\n" "  # NFT_COUNTER='counter'"
        printf "%s\n" "$(get_value_hand_param "NFT_COUNTER" "counter")"
        printf "%s\n" "  ### IP сети, которые будут натиться"
        printf "%s\n" "  # NFT_NAT_NET=192.168.125.0/24, 192.168.126.0/24,192.168.225.0/24,192.168.226.0/24"
        printf "%s\n" "$(get_value_hand_param "NFT_NAT_NET" "")"
        printf "%s\n" "  ### Список доверенных адресов из ИНЕТ'а"
        printf "%s\n" "  # NFT_LIST_TRUST_WAN='cl.vpn.mrovo.ru, cl-ang.vpn.mrovo.ru'"
        printf "%s\n" "$(get_value_hand_param "NFT_LIST_TRUST_WAN" "cl.vpn.mrovo.ru, cl-ang.vpn.mrovo.ru")"
        printf "%s\n" "  ### Список доверенных адресов из LAN'ов"
        printf "%s\n" "  # NFT_LIST_TRUST_VPN=192.168.125.0/24, 192.168.126.55"
        printf "%s\n" "$(get_value_hand_param "NFT_LIST_TRUST_VPN" "")"
        printf "%s\n" "  ### Список адресов, которым разрешен доступ к LAN'ам"
        printf "%s\n" "  # NFT_LIST_VPN=192.168.15.10, 192.168.15.11, 192.168.126.0/24"
        printf "%s\n" "$(get_value_hand_param "NFT_LIST_VPN" "")"
        printf "%s\n" "  ### Список адресов, которым разрешен доступ только к LAN'ам"
        printf "%s\n" "  # NFT_LIST_VPN_ONLY=192.168.15.12, 192.168.15.13, 192.168.16.0/24"
        printf "%s\n" "$(get_value_hand_param "NFT_LIST_VPN_ONLY" "")"
        printf "%s\n" "  ### Список адресов, которым запрещен доступ к INET'у"
        printf "%s\n" "  # NFT_LIST_INET_DROP=192.168.15.14, 192.168.15.15, 192.168.17.0/24"
        printf "%s\n" "$(get_value_hand_param "NFT_LIST_INET_DROP" "")"
        printf "%s\n" "  ### DNS сервер локальной сети"
        printf "%s\n" "  # NFT_DNS_LOCALNET=192.168.18.33"
        printf "%s\n" "$(get_value_hand_param "NFT_DNS_LOCALNET" "")"
        printf "%s\n" "  ### DNS домены поиска для локальной сети"
        printf "%s\n" "  # NFT_SEARCH_DOMAIN_LOCALNET='domain1.qq domain2.df'"
        printf "%s\n" "$(get_value_hand_param "NFT_SEARCH_DOMAIN_LOCALNET" "")"
        printf "%s\n" "  ### Какой DNS сервер установлен и используется на VDS. Но мы их не настраиваем ПОКА"
        printf "%s\n" "  ### 0 - systemd_resolved; 1 - dnsmasq"
        printf "%s\n" "  ### TODO ПОКА не используется."
        printf "%s\n" "  # USED_DNS=0"
        printf "%s\n" "USED_DNS='0'"
        printf "%s\n" "  ### Список proto.port:ip.port для правила DNAT"
        printf "%s\n" "  # NFT_MAP_DNAT=\"
  #     tcp . 80   : 192.168.15.79 . 80,
  #     tcp . 443  : 192.168.15.79 . 443,
  #     tcp . 8080 : 192.168.15.80 . 80,
  #     tcp . 8443 : 192.168.15.80 . 443,
  #     udp . 443  : 192.168.15.79 . 5555
  # \"
  #  На основе этого создаются два map'а:
  #  1) table ip nat map map_dnat, служит для написания правил DNAT в цепочке table ip nat chain prerouting
  #  2) table ip filter map map_forward_acl_dnat, преобразовается и служит для написания правил в цепочке table ip filter awg_forward
  #"
        printf "%s\n" "$(get_value_hand_param "NFT_MAP_DNAT" "")"
        printf "%s\n" "  ### Список ip . proto . port : action для правила в forward filter"
        printf "%s\n" "  # NFT_MAP_FORWARD_ACL_BEFORE_DNAT=\"192.168.15.79 . tcp . 443 : accept, 192.168.15.79 . tcp . 80 : accept,
  # 192.168.16.79 . tcp . 443 : drop, 192.168.16.79 . tcp . 80 : drop\"
  # На основе этого создается map, который служит для написания правил в цепочке table ip filter awg_forward и
  # имеет приоритет над правилом (вставляется перед правилом) из п.2 параметра NFT_MAP_DNAT
  #"
        printf "%s\n" "$(get_value_hand_param "NFT_MAP_FORWARD_ACL_BEFORE_DNAT" "")"
        printf "%s\n" "  # NFT_MAP_FORWARD_ACL_AFTER_DNAT=
  # формат как в параметре NFT_MAP_FORWARD_ACL_BEFORE_DNAT.
  # На основе этого создается map, который служит для написания правил в цепочке table ip filter awg_forward и
  # не имеет приоритет над правилом (вставляется после правила) из п.2 параметра NFT_MAP_DNAT
  #"
        printf "%s\n" "$(get_value_hand_param "NFT_MAP_FORWARD_ACL_AFTER_DNAT" "")"
        printf "%s\n" "  ### Использовать ARP table или нет"
        printf "%s\n" "  # NFT_USE_ARP_TABLE=(1 OR 0)"
        printf "%s\n" "$(get_value_hand_param "NFT_USE_ARP_TABLE" "0")"
        printf "%s\n" "  ### Список разрешенных сервисов на сервере на внешнем интерфейсе"
        printf "%s\n" "  # NFT_ALLOWED_SERVICES='tcp . 22, tcp . 3306, udp . 53'"
        printf "%s\n" "$(get_value_hand_param "NFT_ALLOWED_SERVICES" "")"
        printf "%s\n" "  ### Список разрешенных сервисов на сервере на внутреннем интерфейсе"
        printf "%s\n" "  # NFT_ALLOWED_SERVICES_VPN='tcp . 22, tcp . 3306, udp . 53'"
        printf "%s\n" "$(get_value_hand_param "NFT_ALLOWED_SERVICES_VPN" "")"
        printf "%s\n" "  ### Имя файла shell-скрипта с пользовательскими правилами nft."
        printf "%s\n" "  ### В файле можно использовать все переменные из файлов params.conf и hand_params.conf."
        printf "%s\n" "  ### Также можно использовать переменные из сформированного файла apply_rules.sh."
        printf "%s\n" "  ### Пример строки из файла:"
        # shellcheck disable=SC2016
        printf "%s\n" '  ### nft insert rule $family $std_table_filter $name_chain_awg_input index 3 iifname "$SERVER_PUB_NIC" ip saddr 0.0.0.0 udp sport 68 ct state new $awg_counter drop comment "Drop DHCP"'
        printf "%s\n" "  # NFT_FILENAME_CUSTOM_RULES=custom_rules.sh"
        printf "%s\n" "$(get_value_hand_param "NFT_FILENAME_CUSTOM_RULES" "custom_rules.sh")"
        printf "%s\n" "  # NFT_MAP_ALLOWED_SERVICE_SRC=\"192.168.15.79 . tcp . 443 : accept, 192.168.15.79 . tcp . 80 : accept\""
        printf "%s\n" "$(get_value_hand_param "NFT_MAP_ALLOWED_SERVICE_SRC" "")"
        printf "%s\n" "##### ФЛАГИ #####"
        printf "%s\n" "  # флаг удаления IP из бана, если он связался с сервисом WG (AWG)"
        printf "%s\n" "  #    =0 - не удаляет"
        printf "%s\n" "  #   <>0 - удаляет"
        printf "%s\n" "$(get_value_hand_param "FLAG_REMOVE_BAN_AFTER_RESPONSE" 0)"
    } >> "${file_hand_params}"
    # работа с настройками для iptables
    #if which iptables > /dev/null 2>&1; then
    if command -v iptables >/dev/null 2>&1; then
        # shellcheck disable=SC2154
        inst_iptables "${file_rules_firewall}"
    #elif which nft > /dev/null 2>&1; then
    elif command -v nft >/dev/null 2>&1; then
        inst_nftables
    else
        err "Нет поддерживаемого файервола (iptables или nftables)."
        err "Если используется какой-то другой файервол, то настройте его сами."
        err "Создайте скрипты с добавлением и удалением правил, и подключите их в файл конфигурации Wireguard."
        err "Например:"
        err "    [Interface]"
        err "    .............."
        err "    PostUp = <СкриптИнициализацииПравилФайервола.sh>"
        err "    PostDown = <СкриптОчисткиПравилФайервола.sh>"
        err "    .............."
    fi
    if command -v "${_quick_bin}" >/dev/null 2>&1; then
        restart_wg
    fi
    debug "wg_install END =============================================="
}

wg_uninstall() {
    debug "wg_uninstall BEGIN ============================================"

    debug "wg_uninstall END =============================================="
}

# Возвращает 0, если разрешено менять файл конфигурации сервера
# (не включен dry_run ИЛИ явно задан обходной флаг gpdri=1)
# shellcheck disable=2154
_can_modify_server_conf() {
    [ -z "${dry_run}" ] || [ "${dry_run}" = "0" ] || [ "${gpdri}" = "1" ]
}

# Выводит клиентов из конфига.
# $1 - файл конфига (awg0.conf)
# $2 - режим: "managed" (только с # NAME) или "all" (все [Peer]). По-умолчанию: all
# $3 - фильтр по точному имени клиента (опционально)
_parse_peers() {
    debug "_parse_peers BEGIN ============================================"
    debug "ARGS:" "$@"
    local _wg_conf="${1:-"${FILE_CONF_WG}"}"
    if [ -z "$_wg_conf" ] || [ ! -f "${_wg_conf}" ]; then
        err "\$WG_CONFIG_FILE ($_wg_conf): НЕ задан или НЕ существует!"
    fi
    debug "_wg_conf: ${_wg_conf}"
    # Запускаем awk и передаем внутрь две внешние shell-переменные:
    # mode ("managed" или "all") и target (имя конкретного клиента или пусто)
    awk -v mode="${2:-managed}" -v target="${3:-}" '
        # Объявляем функцию, которая срабатывает, когда секция [Peer] закончилась
        # и пора решить, выводить ли её на экран
        function flush_peer() {
            # Если мы до этого читали не секцию [Peer] (например, [Interface]), выходим
            if (!in_peer) return
            # Если задан поиск по конкретному имени (target), а имя пира не совпало — пропускаем
            if (target != "" && name != target) return
            # Если включен режим только управляемых клиентов ("managed"), а # NAME не найден — пропускаем
            if (mode == "managed" && name == "") return

            # Выбираем IP для отображения: если в конфиге есть # IP — берем его,
            # иначе берем первый адрес из строки AllowedIPs
            disp_ip = (ip != "" ? ip : first_allowed)
            
            # Если имя найдено — увеличиваем счетчик и печатаем строку управляемого клиента
            if (name != "") {
                count++
                printf "%d) %s;\t%s\n", count, name, disp_ip
            } else {
                # Иначе (в режиме "all") печатаем как неуправляемого пира с его PublicKey
                count++
                printf "%d) [unmanaged];\t%s\t(%s)\n", count, disp_ip, pubkey
            }
        }

        # Правило срабатывает на любую строку, начинающуюся с "[" (например, [Interface] или [Peer])
        /^\[/ {
            # Сначала обрабатываем и выводим предыдущую накопленную секцию
            flush_peer()
            # Проверяем, является ли новая секция именно [Peer] (1 — да, 0 — нет)
            in_peer = ($0 ~ /^\[Peer\]/)
            # Сбрасываем переменные для новой секции
            name = ""; ip = ""; pubkey = ""; first_allowed = ""
            # Переходим к чтению следующей строки файла
            next
        }

        # Блок выполняется для всех строк внутри секции [Peer]
        in_peer {
            # Если строка вида "# NAME = ..." (с любым числом пробелов)
            if ($0 ~ /^[[:space:]]*#[[:space:]]*NAME[[:space:]]*=/) {
                # Удаляем всё от начала строки до знака "=" и пробелы после него
                sub(/^[[:space:]]*#[[:space:]]*NAME[[:space:]]*=[[:space:]]*/, "", $0)
                # Удаляем пробелы в конце строки
                sub(/[[:space:]]*$/, "", $0)
                # Сохраняем чистое имя клиента
                name = $0
            } 
            # Аналогично извлекаем значение из "# IP = ..."
            else if ($0 ~ /^[[:space:]]*#[[:space:]]*IP[[:space:]]*=/) {
                sub(/^[[:space:]]*#[[:space:]]*IP[[:space:]]*=[[:space:]]*/, "", $0)
                sub(/[[:space:]]*$/, "", $0)
                ip = $0
            } 
            # Аналогично извлекаем PublicKey
            else if ($0 ~ /^[[:space:]]*PublicKey[[:space:]]*=/) {
                sub(/^[[:space:]]*PublicKey[[:space:]]*=[[:space:]]*/, "", $0)
                sub(/[[:space:]]*$/, "", $0)
                pubkey = $0
            } 
            # Извлекаем первый IP из списка AllowedIPs (на случай, если # IP не задан)
            else if ($0 ~ /^[[:space:]]*AllowedIPs[[:space:]]*=/) {
                sub(/^[[:space:]]*AllowedIPs[[:space:]]*=[[:space:]]*/, "", $0)
                # Разрезаем строку по запятой в массив a
                split($0, a, ",")
                # Убираем пробелы по краям первого элемента массива
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", a[1])
                first_allowed = a[1]
            }
        }
        # Когда файл закончился, сбрасываем последнюю накопленную секцию [Peer]
        END { flush_peer() }
    ' "${_wg_conf}"
    debug "_parse_peers END =============================================="
}

# Удаляет клиента из конфига
# $1 - имя клиента (value из '# NAME = value)
# $2 - файл конфига (awg0.conf, wg0.conf)
_delete_peer_by_name() {
    debug "_delete_peer_by_name BEGIN =============================================="
    debug "ARGS:" "$@"
    local _name="$1"
    local _file_wg="$2"
    local _tmp_file="${_file_wg}.tmp.$$"
    local res
    if ! _can_modify_server_conf; then
        prefix_msg_line='DRY_RUN ::' msg_color="${PURPLE}" msg "Удаление пира '${_name}' из файла '${_file_wg}'"
        return 0
    fi
    if awk -v target="${_name}" '
        # Функция вывода накопленного блока текста
        function flush_block() {
            # Если буфер пуст (самое начало файла) — ничего не делаем
            if (block == "") return
            # Печатаем блок обратно в файл ТОЛЬКО если это не [Peer]
            # ИЛИ если имя клиента в этом [Peer] не совпадает с удаляемым (target)
            if (!in_peer || name != target) {
                printf "%s", block
            }
        }

        # Встретили заголовок новой секции ([Interface] или [Peer])
        /^\[/ {
            # Решаем судьбу предыдущего блока (печатаем или выбрасываем)
            flush_block()
            # Определяем, началась ли секция [Peer]
            in_peer = ($0 ~ /^\[Peer\]/)
            # Очищаем имя для новой секции
            name = ""
            # Начинаем копить новый блок с текущей строки заголовка
            block = $0 "\n"
            next
        }

        # Для всех остальных строк файла (включая строки до первой секции, если они есть)
        {
            # Если мы внутри [Peer] и встретили строку "# NAME = ..."
            if (in_peer && $0 ~ /^[[:space:]]*#[[:space:]]*NAME[[:space:]]*=/) {
                # Копируем строку во временную переменную, чтобы не испортить оригинал $0
                line = $0
                sub(/^[[:space:]]*#[[:space:]]*NAME[[:space:]]*=[[:space:]]*/, "", line)
                sub(/[[:space:]]*$/, "", line)
                name = line
            }
            # Дописываем текущую строку в буфер блока без изменений
            block = block $0 "\n"
        }

        # В конце файла обрабатываем последний накопленный блок
        END { flush_block() }
    ' "${_file_wg}" > "${_tmp_file}" && mv "${_tmp_file}" "${_file_wg}"; then
        chmod 0600 "${_file_wg}"
        res=0
    else
        rm -f "${_tmp_file}"
        err "Ошибка при удалении клиента '${_name}' из файла '${_file_wg}'"
        res=1
    fi
    debug "_delete_peer_by_name END =============================================="
    # shellcheck disable=2086
    return $res
}

# Проверить управляется ли клиент данным скриптом, т.е. можно ли удалять этого клиента или обновлять о нем информацию
# $1 - имя клиента, должно быть точное совпадение
# $2 - имя файла конфигурации Wireguard
check_can_managed_client() {
    local _name="$1"
    local _file_wg="$2"

    if [ -z "${_name}" ] || [ ! -f "${_file_wg}" ];then
        err "check_can_managed_client: не передано имя клиента, или имя файла конфигурации, или нет файла конфигурации"
        return 1
    fi
    [ -n "$(_parse_peers "${_file_wg}" "managed" "${_name}")" ]
}

# Поиск клиента по имени в файле конфигурации сервера
# $1 - имя клиента для поиска
# $2 имя файла настроек сервера ...wg<N>.conf
search_client() {
    check_can_managed_client "$1" "$2"
}

# Удалить файлы настроек для клиента
# $1 имя клиента
# $2 имя файла настроек сервера ...wg<N>.conf
delete_client_config_serv() {
    local _name="$1"
    local _file_wg="${2:-"${FILE_CONF_WG}"}"
    if [ -n "${_name}" ]; then
        local clnt_cfg="$(_join_path "${path_out}" "${_name}-client.conf")"
        local serv_cfg="$(_join_path "${path_out}" "${_name}-server.conf")"
        local clnt_qrc="$(_join_path "${path_out}" "${_name}-qrcode.png")"
        pipe_verbose=1 exec_pipe 'rm -f "$1"' "${clnt_cfg}"
        pipe_verbose=1 exec_pipe 'rm -f "$1"' "${serv_cfg}"
        pipe_verbose=1 exec_pipe 'rm -f "$1"' "${clnt_qrc}"
        pipe_verbose=1 exec_pipe 'rm -f "$1"' "${clnt_qrc}.ansiutf8"
        # удалить в файле конфигурации сервера инфу о клиенте
        _delete_peer_by_name "${_name}" "${_file_wg}"
    fi
}

# функция работы с клиентом
# $1 action - указывает, что делать, обязательный параметр
# $2 name   - имя клиента, опциональный параметр
# клиенты в файле конфигурации [a]wg<N>.conf описываются следующим образом
# ### [Peer]
# ### # NAME = ClientName   - имя клиента, обязательно
# ### # IP   = ClientIP     - IP алрес клиента, опционально. Если отстуствует, то взять первый IP из AllowedIPS
# ### остальные параметры Wireguard для этого клиента до следующего [Peer] или до конца файла
client_action() {
    debug "client_action BEGIN ============================"
    # shellcheck disable=SC2116
    debug "client_action; args: $(echo "$@")"
    FILE_CONF_WG="$(get_name_conf_file_wg "${INST_SERVER_WG_NIC}")"
    local _action="$1"
    local _name="$2"
    debug "_name: ${_name}"

    local _file_wg="${FILE_CONF_WG}"

    local _s=''
    debug "_file_wg: ${_file_wg}"
    case "${_action}" in
    'list')
        if [ -n "${_name}" ] && ! check_can_managed_client "${_name}" "${_file_wg}"; then
            msg "Клиент ${_name} не может управляться данным скриптом"
            return 1
        fi
        # local _count_clients="$(grep -c "\[Peer\]" "${_file_wg}")"
        if [ -z "${list_all}" ] || [ "${list_all}" = "0" ]; then
            msg "Управляемые данным скриптом клиенты в конфигурации ${_file_wg}:\n"
            _s="$(_parse_peers "${_file_wg}" 'managed' "${_name}")"
        else
            msg "Все клиенты в конфигурации ${_file_wg}:\n"
            _s="$(_parse_peers "${_file_wg}" 'all' "${_name}")"
        fi
        # msg "${_s}"
        printf "%s\n" "${_s}"
    ;;
    'del')
        # Проверить что передано имя клиента
        if [ -z "${_name}" ]; then
            err "client del: Не указано обязательное имя клиента для удаления"
            exit 1
        fi
        if [ -n "${_name}" ] && ! check_can_managed_client "${_name}" "${_file_wg}"; then
            msg "Клиент ${_name} не может управляться данным скриптом"
            return 1
        fi
        delete_client_config_serv "${_name}" "${_file_wg}"
    ;;
    'add')
        # Проверить что передано имя клиента
        if [ -z "${_name}" ]; then
            err "client new : Не указано обязательное имя клиента для его создания"
            exit 1
        fi
        # Подготовить адрес:порт для подключения клиента Wireguard
        # И если тип адреса SERVER_PUB_IP есть IPv6, то добавить по краям []
        if check_ipv6_addr "${SERVER_PUB_IP}"; then
            if ! _startswith "${SERVER_PUB_IP}" "["; then
                SERVER_PUB_IP="[${SERVER_PUB_IP}"
            fi
            if ! _endswith "${SERVER_PUB_IP}" "]"; then
                SERVER_PUB_IP="${SERVER_PUB_IP}]"
            fi
            debug "client new : Адрес для подключения к серверу ${SERVER_PUB_IP}"
        elif check_ipv4_addr "${SERVER_PUB_IP}"; then
            debug "client new : Адрес для подключения к серверу ${SERVER_PUB_IP}"
        else
            err "client new : Неверный адрес ${SERVER_PUB_IP} для подключения к серверу Wireguard"
            exit 1
        fi
        # Найти в файле конфигурации сервера ListenPort и использовать значение как порт для подключения
        # Иначе взять ${SERVER_PORT}
        local _port="$(grep -E '^\s*ListenPort' "${_file_wg}" | sed -En 's/^\s*ListenPort\s*=\s*([0-9]*).*$/\1/p')"
        if [ -z "${_port}" ]; then
            _port="${SERVER_PORT}"
        fi
        debug "client new : _port: ${_port}"
        local _endpoint="${SERVER_PUB_IP}:${_port}"
        debug "client new : _endpoint: ${_endpoint}"
        # AllowedIPs для клиента
        local _allowed_ips_client='0.0.0.0/0'
        if [ -n "${use_ipv6}" ] && [ "${use_ipv6}" = "1" ]; then
            local _allowed_ips_client="${_allowed_ips_client}, ::0/0"
        fi
        debug "client new : _allowed_ips_client: ${_allowed_ips_client}"
        # IPv4 клиента
        # Проверить что передали ipv4 и ipv6, если указано использовать ipv6 (есть аргумент --use-ipv6)
        if [ -z "${ipv4}" ]; then
            err "client new : Для сервера Wireguard должен быть обязательно указан IPv4"
            return 1
        fi
        # WIREGUARD SERVER IPv6/MASK
        if [ -z "${ipv6}" ]; then
            if [ -n "${use_ipv6}" ] && [ "${use_ipv6}" != "0" ]; then
                err "client new : Т.к. --use-ipv6 указан в аргументах запуска, то адрес ipv6 обязателен. А он не указан"
                return 1
            fi
        fi
        # адрес клиента с маской 32
        local _ipv4_client=''
        if [ -n "${ipv4}" ]; then
            _ipv4_client="$(get_item_str "$(get_ip_mask_4 "${ipv4}")" "ip")/32"
        fi
        # IPv6 клиента с префиксом 128
        local _ipv6_client=""
        if [ -n "${ipv6}" ]; then
            _ipv6_client="$(get_item_str "$(get_ip_mask_6 "${ipv6}")" "ip")/128"
        fi
        debug "client new : _ipv4_client: ${_ipv4_client}"
        debug "client new : _ipv6_client: ${_ipv6_client}"
        local _address="${_ipv4_client}"
        if [ -n "${use_ipv6}" ] && [ "${use_ipv6}" != "0" ] && [ -n "${_ipv6_client}" ]; then
            if [ -z "${ipv4}" ]; then
                local _address="${_ipv6_client}"
            else
                local _address="${_ipv4_client}, ${_ipv6_client}"
            fi
        fi
        debug "client new : Address: ${_address}"
        # AllowedIPs для сервера
        local _allowed_ips_srv="${_address}"
        if [ -n "${client_allowed_ips}" ]; then
            _allowed_ips_srv="${_allowed_ips_srv}, ${client_allowed_ips}"
        fi
        debug "client new : _allowed_ips_srv: ${_allowed_ips_srv}"
        # DNS для клиента $dns_list
        dns_list=${dns_list:=${DEF_CLIENT_DNS}}
        debug "client new : dns_list: ${dns_list}"
        # сформировать ключи для клиента
        local _key_tool
        if ! _key_tool="$(_get_key_tool)"; then
            err "client add : Не найдена утилита для генерации ключей (${name_service} или wg)."
            return 1
        fi
        local _client_key_priv="$("${_key_tool}" genkey)"
        local _client_key_pub="$(printf "%s" "${_client_key_priv}" | "${_key_tool}" pubkey)"
        local _client_key_pkey="$("${_key_tool}" genpsk)"
        # имена файлов конфигурации для клиента
        local clnt_cfg="$(_join_path "${path_out}" "${_name}-client.conf")"
        local serv_cfg="$(_join_path "${path_out}" "${_name}-server.conf")"
        local clnt_qrc="$(_join_path "${path_out}" "${_name}-qrcode.png")"

        # найти клиента с именем ${_name}, и если есть, то сначала удалить строки из wg.conf для его конфигурации
        # и затем создать новые строки
        if search_client "${_name}" "${_file_wg}"; then
            debug "client new : Клиент с именем ${_name} уже есть. Его удаляем"
            _delete_peer_by_name "${_name}" "${_file_wg}"
        fi

        # сформировать файлы конфигурации для клиента
        # [Interface]
        # PrivateKey = $client_key_priv
        # Address = 10.16.16.4/24
        # DNS = 9.9.9.9, 149.112.112.112
        #
        # [Peer]
        # PublicKey = $SERVER_PUB_KEY
        # PresharedKey = $client_key_pkey
        # Endpoint = 77.105.139.99:51820
        # AllowedIPs = 0.0.0.0/0, ::0/0
        # (Опционально, но важно для клиентов за NAT)
        # Интервал в секундах для отправки keep-alive пакетов, чтобы сохранить соединение.
        # PersistentKeepalive = 25
        # ....
        local _old_umask
        _old_umask="$(umask)"
        umask 077        
        # подготовить строку с PersistentKeepalive
        local str_keepalive=""
        if [ -n "$keepalive" ] && [ "$keepalive" != "0" ]; then
            # проверить валидность $keepalive, д.б. числом
            if (_validate_int "$keepalive"); then
                local str_keepalive="PersistentKeepalive = ${keepalive}"
            fi
        fi
        debug "client new : str_keepalive: $str_keepalive"
        # Строка с MTU
        # Приоритет MTU для клиента: 1) -m -> 2) --option CLIENT_MTU -> 3) CLIENT_MTU из --params -> 4) DEF_CLIENT_MTU (unset)
        # $client_mtu_arg вычисляется в main() как пересечение --mtu и --option 'CLIENT_MTU=...'
        # проверка на пустое значение и если client_mtu_arg (не было задано в аргументах), то взять из $file_params или использовать дефолтный
        local _raw_clnt_mtu="${client_mtu_arg:-"${CLIENT_MTU:-${DEF_CLIENT_MTU}}"}"
        local str_mtu=""
        if [ -n "${_raw_clnt_mtu}" ]; then
            local _valid_clnt_mtu
            if _valid_clnt_mtu="$(_validate_mtu "${_raw_clnt_mtu}")"; then
                str_mtu="MTU = ${_valid_clnt_mtu}"
            fi
        fi
        debug "client new : str_mtu: ${str_mtu}"
        #
        {
            printf "[Interface]\n"
            printf "PrivateKey = %s\n" "${_client_key_priv}"
            printf "Address = %s\n" "${_address}"
            printf "DNS = %s\n" "${dns_list}"
            if [ -n "${str_mtu}" ]; then
                printf "%s\n" "${str_mtu}"
            fi
            if [ "${name_service}" = "awg" ]; then
                # shellcheck disable=SC2086
                printf "%s\n" "$(_print_awg_params 'client' ${NAME_PARAMS_OBFUSCATION_COMMON} ${NAME_PARAMS_OBFUSCATION_CLIENT} ${NAME_PARAMS_OBFUSCATION_LOCAL})"
            fi
            printf "\n"
            printf "[Peer]\n"
            printf "PublicKey = %s\n" "${SERVER_PUB_KEY}"
            printf "PresharedKey = %s\n" "${_client_key_pkey}"
            printf "Endpoint = %s\n" "${_endpoint}"
            printf "AllowedIPs = %s\n" "${_allowed_ips_client}"
        } >  "${clnt_cfg}"
        if [ -n "$str_keepalive" ]; then
            printf "%s\n" "${str_keepalive}" >> "${clnt_cfg}";
        fi

        # сформировать файлы конфигурации для сервера
        # [Peer]
        # # NAME = name_client - required
        # # IP = ip_client - optional
        # PublicKey = $client_key_pub
        # PresharedKey = $client_key_pkey
        # AllowedIPs = 10.16.16.4/32
        # файл конфигурации для сервера в $path_out
        local _name_client="# NAME = ${_name}"
        local _ip_client="# IP = ${_address}"
        debug "_name_client: ${_name_client}"
        debug "_ip_client: ${_ip_client}"
        local l1="$(printf "[Peer]")"
        local l2="$(printf "%s" "${_name_client}")"
        local l3="$(printf "%s" "${_ip_client}")"
        local l4="$(printf "PublicKey = %s" "${_client_key_pub}")"
        local l5="$(printf "PresharedKey = %s" "${_client_key_pkey}")"
        local l6="$(printf "AllowedIPs = %s" "${_allowed_ips_srv}")"
        {
            printf "%s\n" "${l1}"
            printf "%s\n" "${l2}"
            printf "%s\n" "${l3}"
            printf "%s\n" "${l4}"
            printf "%s\n" "${l5}"
            printf "%s\n" "${l6}"
        } >  "${serv_cfg}"
        # shellcheck disable=2154
        # теперь все тоже самое записать в файл конфигурации для сервера $_file_wg
        if _can_modify_server_conf; then
            {
                printf "%s\n" "${l1}"
                printf "%s\n" "${l2}"
                printf "%s\n" "${l3}"
                printf "%s\n" "${l4}"
                printf "%s\n" "${l5}"
                printf "%s\n" "${l6}"
            } >> "${_file_wg}"
        else
            prefix_msg_line='DRY_RUN ::' msg_color="${PURPLE}" msg "Добавление пира '${_name}' в '${_file_wg}'"
        fi

        # сформировать QR-код для клиента
        if command -v qrencode >/dev/null; then
            debug "Формируем QR-код для клиента в файл ${clnt_qrc}"
            qrencode -t ansiutf8 -l L -o "${clnt_qrc}.ansiutf8" < "${clnt_cfg}"
            qrencode -l L -o "${clnt_qrc}" < "${clnt_cfg}"
        fi
        umask "${_old_umask}"
    ;;
    'count')
        # Количество активных клиентов на текущий момент
        wg_v=$("$name_service" show)
        wg_v=$(echo "$wg_v" | grep latest | sed -En 's/^ *latest handshake: *(([^ ].*) *ago|(now)) *$/\1/Ip' | awk '{
            if ($0 !~ /day|hour|month|year/)
            {
                is_less=0
                if ($0 ~ /minute/) {
                if ($1 <= 3) print $0
                } else print $0
            }
        }')
        if [ -n "${wg_v}" ]; then
            wg_v=$(echo "${wg_v}" | wc -l | sed -E 's/^[[:space:]]*//; s/[[:space:]]*$//')
        else
            wg_v=0
        fi
        debug "wg_v: $wg_v"
        echo "$wg_v"
    ;;
    esac
    debug "client_action END   ============================"
}

_test_(){
    if [ -z "$1" ]; then
        echo "Использование: $0 test <имя_функции> [аргументы...]"
        echo "Доступные функции в скрипте:"
        awk '
            /^[[:space:]]*[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]*\(\)/ {
                name = $0
                sub(/^[[:space:]]*/, "", name)
                sub(/[[:space:]]*\(\).*/, "", name)
                if (name != "_test_") print "  " name
            }
        ' "$0"
        err "ERROR: не указано имя функции для тестирования"
        return 127
    fi

    local _test_cmd="$1"
    shift
    case "$(LC_ALL=C type "$_test_cmd" 2>/dev/null)" in
        *"function"* | *функция*)
            # is_debug=1
            debug "test: $_test_cmd $*"
            "$_test_cmd" "$@"
            return $?
            ;;
        *)
            err "ERROR: функция '$_test_cmd' не найдена" >&2
            return 127
            ;;
    esac
}
# +++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++
# +++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++
# +++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++
# +++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++

# shellcheck disable=SC2317
main() {
    debug "main BEGIN +++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
    if [ -z "$1" ]; then
        show_help
        return 1
    elif _startswith "$1" "-"; then
        err "Не указана команда ([ ${ARR_CMD} ]) перед флагом $1"
        show_help
        return 1
    else
        local cmd="$1"
        shift
    fi
    # Проверить на допустимость команды, она должна быть одной из списка ARR_CMD
    local l_cmd="$(echo " ${ARR_CMD} " | sed -En "s/.*( $cmd ).*/\1/p" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    if [ -z "${l_cmd}" ]; then
        err "Неверная команда: ${cmd}"
        show_help
        exit 1
    fi
    # Разбор аргументов
    local _a_file_params=""
    local _a_file_config=""
    local _a_path_out=""
    local _a_path_wg=""
    local client_name=""
    local _a_file_rules_firewall=""
    local _a_file_hand_params=""
    local nic_name_arg=""
    local _a_name_service=""
    local _a_option=""
    local arg2test=""
    local no_backup=0

    # Нормализация аргументов: превращаем --opt=val и -o=val в два отдельных аргумента (--opt val)
    if [ "${cmd}" != "test" ]; then
        local _arg _k _v
        local _count=$#
        while [ $_count -gt 0 ]; do
            _arg="$1"
            shift
            _count=$((_count - 1))
            case "${_arg}" in
                --[!-=]*=* | -[!-=]*=*)
                    # Помечаем, что значение пришло через '=', чтобы булевый флаг не съел следующий обычный аргумент
                    set -- "$@" "${_arg%%=*}" "__EQ__${_arg#*=}"
                    ;;
                *)
                    set -- "$@" "${_arg}"
                    ;;
            esac
        done
    fi

    while [ ${#} -gt 0 ]; do
        case "${1}" in
            -c | --config)
                _need_arg $# "$1" || return 1
                _a_file_config="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -p | --params)
                _need_arg $# "$1" || return 1
                _a_file_params="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -o | --out-path)
                _need_arg $# "$1" || return 1
                _a_path_out="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -w | --wg-path)
                _need_arg $# "$1" || return 1
                _a_path_wg="$(_trim "${2#__EQ__}")"
                shift
            ;;
            --debug)
                # is_debug='1'
                _read_bool_flag is_debug "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            -h | --help)
                show_help
                exit 0
            ;;
            -6 | --use-ipv6)
                # TODO пока не реализовано, поэтому use_ipv6 = 0. Не реализовано из-за iptables6
                # use_ipv6='1'
                _read_bool_flag use_ipv6 "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            --dry-run)
                # dry_run='1'
                _read_bool_flag dry_run "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            -r | --rules-iptables)
                _need_arg $# "$1" || return 1
                _a_file_rules_firewall="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -d | --hand-params)
                _need_arg $# "$1" || return 1
                _a_file_hand_params="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -u | --update-args)
                # флаг, что надо обновить файл с аргументами соответственно текущим аргументам командной строки
                # is_update_file_args=1
                _read_bool_flag is_update_file_args "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            -a | --action)
                _need_arg $# "$1" || return 1
                action="$(_trim "${2#__EQ__}")"
                shift
            ;;
            --ip4)
                # <address/mask>
                _need_arg $# "$1" || return 1
                ipv4="$(_trim "${2#__EQ__}")"
                shift
            ;;
            --ip6)
                # <address/mask>
                _need_arg $# "$1" || return 1
                ipv6="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -e | --allowed_ips | --allowed-ips)
                # <address/mask>
                _need_arg $# "$1" || return 1
                client_allowed_ips="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -m | --mtu)
                _need_arg $# "$1" || return 1
                client_mtu="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -n | --name)
                # <address/mask>
                _need_arg $# "$1" || return 1
                client_name="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -x | --allow-lxc)
                # флаг, что не блокировать установку WIREGUARD в контейнеры и VM LXD"
                # allow_lxc=1
                _read_bool_flag allow_lxc "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            -i | --wg-nic)
                # <nic_name_arg>    - имя интерфейса сервера WIREGUARD"
                _need_arg $# "$1" || return 1
                nic_name_arg="$(_trim "${2#__EQ__}")"
                shift
            ;;
            --dns)
                # <dns1,dns2>   - список ip адресов DNS"
                _need_arg $# "$1" || return 1
                dns_list="$(_trim "${2#__EQ__}")"
                shift
            ;;
            --all)
                #   - получить список всех клиентов, не только управляемых"
                # list_all=1
                _read_bool_flag list_all "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            -k | --keepalive)
                _need_arg $# "$1" || return 1
                keepalive="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -s | --service)
                _need_arg $# "$1" || return 1
                _a_name_service="$(_trim "${2#__EQ__}")"
                shift
            ;;
            -t | --option)
                _need_arg $# "$1" || return 1
                _a_option="$(_trim "${2#__EQ__}")"
                debug "Парсить опции $_a_option"
                parse_options "$_a_option" "ARG_"
                shift
            ;;
            -U | --update-pkg)
                # update_pkg=1
                _read_bool_flag update_pkg "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            -B | --no-backup)
                # no_backup=1
                _read_bool_flag no_backup "$2"
                _rc=$?
                [ $_rc -eq 2 ] && return 1
                [ $_rc -eq 0 ] && shift                
            ;;
            *)
                if [ ! "$cmd" = "test" ]; then
                    err "Неверный параметр: ${1}"
                    return 1
                else
                    arg2test="$(printf '%s %s' "${arg2test}" "${1}")";
                fi
            ;;
        esac
        shift 1
    done
    debug "Инициализация..."
    update_pkg="${update_pkg:-0}"
    is_update_file_args="${is_update_file_args:-0}"
    local _def_path_wg="/etc/wireguard"

    # Тестирование
    #shellcheck disable=2086
    if [ "${cmd}" = "test" ]; then
        _test_ $arg2test
        return $?
    fi

    # Синхронизируем аргументы и файл сохраненных аргументов
    file_args="$(_add_current_dot "${file_args}")"
    mkdir -p "$(dirname "${file_args}")" > /dev/null
    if [ -f "${file_args}" ]; then
        # shellcheck source=/dev/null
        . "${file_args}"
    fi
    ### name_service
    name_service="${_a_name_service:-${name_service:-wg}}"
    [ "${name_service}" = "awg" ] && _def_path_wg="/etc/amnezia/amneziawg"

# TODO потом псоле провенрок удалить
    # # Блокируем install и prepare для awg на Alpine Linux
    # # if [ "${name_service}" = "awg" ] && { [ "${cmd}" = "install" ] || [ "${cmd}" = "prepare" ]; }; then
    # if [ "${name_service}" = "awg" ] && { [ "${cmd}" = "install" ]; }; then
    #     local _chk_os
    #     _chk_os="$(get_item_str "$(check_os 2)" "id")"
    #     if [ "${_chk_os}" = "alpine" ]; then
    #         err "Установка и настройка сервиса AmneziaWG (awg) на Alpine Linux не поддерживается."
    #         err "Используйте Debian/Ubuntu или выберите стандартный WireGuard (-s wg)."
    #         exit 1
    #     fi
    # fi

    # Установить пакеты, требующиеся для работы скрипта
    # local r="$(check_os 2)"
    # проверка $cmd, что это не client, для client нет смысла в init_os
    if [ "${cmd}" != "client" ]; then
        if [ -z "${is_debug}" ] || [ "${is_debug}" = 0 ]; then
            # init_os для реальной работы
            init_os > /dev/null 2>&1
        else
           # init_os для дебага
            init_os
        fi
    fi

    debug "Инициализация закончилась..."

    ### Обрабатываем аргументы командной строки, которые сохраняются в файл аргументов
    ### path_wg
    local _a_path_wg="$(realpath -m "$(_add_current_dot "${_a_path_wg:-${path_wg:-${_def_path_wg}}}")")"
    set_var path_wg "${path_wg}" "${_a_path_wg}"
    ### file_config
    # 1-й вариант если путь относительный — резолвим от текущей директории запуска скрипта
    # _a_file_config="$(realpath -m "$(_add_current_dot "${_a_file_config:-${file_config:-$VARS_FOR_INSTALL}}")")"
    # 2-й вариант, относительный --config клеится к path_wg, как params.conf
    temp_path="$(_join_path "${path_wg}" "$(_add_current_dot "${_a_file_config:-${file_config:-$VARS_FOR_INSTALL}}")")"
    _a_file_config="$(realpath -m "${temp_path}")"
    ### file_params
    local temp_path="$(_join_path "${path_wg}" "$(_add_current_dot "${_a_file_params:-${file_params:-$VARS_PARAMS}}")")"
    local _a_file_params="$(realpath -m "${temp_path}")"
    ### file_hand_params
    temp_path="$(_join_path "${path_wg}" "$(_add_current_dot "${_a_file_hand_params:-${file_hand_params:-${def_file_hand_params}}}")")"
    local _a_file_hand_params="$(realpath -m "${temp_path}")"
    ### path_out
    temp_path="$(_join_path "${path_wg}" "$(_add_current_dot "${_a_path_out:-${path_out:-${def_path_out}}}")")"
    local _a_path_out="$(realpath -m "$(_add_current_dot "${_a_path_out:-${temp_path}}")")"
    local _a_file_rules_firewall="$(_add_current_dot "${_a_file_rules_firewall:-./iptables/default-iptables.rules}")"
    set_var keepalive "0" "${keepalive}"
    set_var file_config "${file_config}" "${_a_file_config}"
    set_var file_params "${file_params}" "${_a_file_params}"
    set_var file_hand_params "${file_hand_params}" "${_a_file_hand_params}"
    set_var path_out "${path_out}" "${_a_path_out}"
    set_var file_rules_firewall "${file_rules_firewall}" "${_a_file_rules_firewall}"
    if [ -z "${use_ipv6}" ]; then
        use_ipv6=0
    fi
    if [ -z "${is_debug}" ]; then
        is_debug=0
    fi
    if [ -z "${dry_run}" ]; then
        dry_run=0
    fi
    list_all="${list_all:=0}"
    # Записать аргументы текущего запуска в файл, если его нет, т.е. запустили в 1-й раз,
    # или указан флаг -u (--update-args)
    if [ -n "${is_update_file_args}" ] && [ "${is_update_file_args}" != "0" ] || [ ! -f "$file_args" ]; then
        {
            printf "# сохраненные аргументы для запуска\n"
            printf "path_wg='%s'\n" "$(_escape_sq "${path_wg}")"
            printf "file_config='%s'\n" "$(_escape_sq "${file_config}")"
            printf "file_params='%s'\n" "$(_escape_sq "${file_params}")"
            printf "file_hand_params='%s'\n" "$(_escape_sq "${file_hand_params}")"
            printf "path_out='%s'\n" "$(_escape_sq "${path_out}")"
            printf "file_rules_firewall='%s'\n" "$(_escape_sq "${file_rules_firewall}")"
            printf "name_service='%s'\n" "$(_escape_sq "${name_service}")"
        } > "${file_args}"
    fi
    # аргументы, которые не сохраняются, не имеют значений по-умолчанию и не настраиваются предварительно
    if [ "${cmd}" = "client" ]; then
        # проверить на валидность action для cmd client
        local l_act="$(echo " ${ACTION_CLIENT} " | sed -En "s/.*( $action ).*/\1/p" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
        if [ -z "${l_act}" ]; then
            err "Неверный аргумент --action ( or -a ) ${action}"
            show_help
            exit 1
        fi
    fi
    # Вычисляются по приоритету аргументы прямые (--mtu, --ip4 и т.д.) и --option 'NAME=VALUE'
    # приоритет в порядке убывания:
    #   1) аргумент прямой формата --NAME_ARG <VALUE_ARG>;
    #   2) аргумент в формате --option 'NAME_ARG=<VALUE_ARG>', соответствующий прямому аргументу
    # Будут пустыми, если нет этого аргумента
    # client_mtu_arg: 
    # Вычислить $client_mtu_arg, в зависимости от приоритетов, и проверить валидность MTU
    # local m_arg="$(get_item_str "$(get_value_hand_param 'CLIENT_MTU' "${DEF_CLIENT_MTU}")" 'CLIENT_MTU')"
    local m_arg="$(get_item_str "$(get_value_hand_param 'CLIENT_MTU')" 'CLIENT_MTU')"
    client_mtu_arg="$(_validate_mtu "${client_mtu:-$m_arg}")"
    # wg_nic имя интерфейса
    # приоритет в порядке убывания: 1) аргумент --wg-nic <VAL>; 2) -t 'SERVER_WG_NIC=<VAL>'
    local m_arg="$(get_item_str "$(get_value_hand_param 'SERVER_WG_NIC')" 'SERVER_WG_NIC')"
    nic_name_arg="${nic_name_arg:-$m_arg}"

    debug "cmd_________________: ${cmd}"
    debug "is_update_file_args_: ${is_update_file_args}"
    debug "is_debug____________: ${is_debug}"
    debug "file_config_________: ${file_config}"
    debug "file_params_________: ${file_params}"
    debug "file_hand_params____: ${file_hand_params}"
    debug "file_rules_firewall_: ${file_rules_firewall}"
    debug "path_out___________ : ${path_out}"
    debug "path_wg____________ : ${path_wg}"
    debug "use_ipv6____________: ${use_ipv6}"
    debug "dry_run_____________: ${dry_run}"
    debug "file_args___________: ${file_args}"
    debug "action______________: ${action}"
    debug "nic_name_arg________: ${nic_name_arg}"
    debug "ipv4________________: ${ipv4}"
    debug "ipv6________________: ${ipv6}"
    debug "client_allowed_ips__: ${client_allowed_ips}"
    debug "client_name_________: ${client_name}"
    debug "client_mtu_arg______: ${client_mtu_arg}"
    debug "dns_list____________: ${dns_list}"
    debug "list_all____________: ${list_all}"
    debug "keepalive___________: ${keepalive}"
    debug "name_service________: ${name_service}"
    debug "update_pkg__________: ${update_pkg}"

    # создать каталоги
    local path_file_params="$(dirname "${file_params}")"
    local path_file_config="$(dirname "${file_config}")"
    debug "Создаем каталоги: ${path_wg} ; ${path_out} ; ${path_file_params}"
    if [ -n "${path_wg}" ]; then mkdir -p "${path_wg}" > /dev/null; fi
    if [ -n "${path_out}" ]; then mkdir -p "${path_out}" > /dev/null; fi
    if [ -n "${path_file_params}" ]; then mkdir -p "${path_file_params}" > /dev/null; fi
    if [ -n "${path_file_config}" ]; then mkdir -p "${path_file_config}" > /dev/null; fi
    # владелец на каталоги
    chown -R root:root "${path_wg}" > /dev/null
    chown -R root:root "${path_out}" > /dev/null
    chown -R root:root "${path_file_params}" > /dev/null
    # установить права на созданные каталоги, их подкаталоги и файлы
    set_mode "${path_wg}"
    set_mode "${path_out}"
    set_mode "${path_file_params}"

    # проверить наличие файла с конфигурацией для установки WG
    if check_file_exists 0 "${file_config}"; then
        # shellcheck source=/dev/null
        . "${file_config}"
    fi
    # переопределить переменную из файла file_config, если есть соответствующий аргумент командной строки --wg-nic <val> || -t "SERVER_WG_NIC=<val>"
    # INST_SERVER_WG_NIC
    if [ -n "${nic_name_arg}" ]; then
        INST_SERVER_WG_NIC="${nic_name_arg}"
    fi
    debug "INST_SERVER_WG_NIC____: ${INST_SERVER_WG_NIC}"
    # INST_SERVER_WG_IPV4/INST_SERVER_WG_IPV4_MASK
    # WIREGUARD SERVER IPv4/MASK
    local _ip_="$(get_ip_mask_4 "${ipv4:-${INST_SERVER_WG_IPV4}}")"
    INST_SERVER_WG_IPV4="$(get_item_str "${_ip_}" "ip")"
    INST_SERVER_WG_IPV4_MASK="$(get_item_str "${_ip_}" "mask")"
    debug "INST_SERVER_WG_IPV4_________: ${INST_SERVER_WG_IPV4}"
    debug "INST_SERVER_WG_IPV4_MASK____: ${INST_SERVER_WG_IPV4_MASK}"
    # INST_SERVER_WG_IPV6/INST_SERVER_WG_IPV6_MASK
    # WIREGUARD SERVER IPv6/MASK
    local _ip_="$(get_ip_mask_6 "${ipv6:-${INST_SERVER_WG_IPV6}}")"
    INST_SERVER_WG_IPV6="$(get_item_str "${_ip_}" "ip")"
    INST_SERVER_WG_IPV6_MASK="$(get_item_str "${_ip_}" "mask")"
    debug "INST_SERVER_WG_IPV6_________: ${INST_SERVER_WG_IPV6}"
    debug "INST_SERVER_WG_IPV6_MASK____: ${INST_SERVER_WG_IPV6_MASK}"
    # INST_CLIENT_DNS

    # Автоматическое резервное копирование перед изменяющими командами (отключается через --no-backup)
    if [ "${no_backup}" != "1" ]; then
        if [ "${cmd}" != "client" ] || { [ "${action}" != "list" ] && [ "${action}" != "l" ] && [ "${action}" != "count" ] && [ "${action}" != "c" ]; }; then
            if ! _backup_configs; then
                err "Прерывание работы из-за ошибки резервного копирования (используйте --no-backup для пропуска)."
                return 1
            fi
        fi
    fi

    case "$cmd" in
        "install")
            # Проверить что из под root и в противном случае прервать выполнение
            check_root
            # Проверить что выполняется в поддерживаемой OS, в противном случае прервать выполнение
            if ! check_os > /dev/null ; then
                err "Прервать выполнение: ОС не поддерживается" >&2
                return 1
            fi
            local os_data="$(check_os)"
            ID="$(get_item_str "${os_data}" 'id')"
            OS="${ID}"
            VERSION_ID="$(get_item_str "${os_data}" 'version_id')"
            # Проверить что выполняется в поддерживаемой системе виртуализации и в противном случае прервать выполнение
            check_virt
            wg_install
        ;;
        "uninstall")
            # удалить установленные пакеты и все созданные каталоги и файлы
            wg_uninstall
        ;;
        "client")
            debug "Client"
            # проверить наличие файла с конфигурацией для установки WG
            if check_file_exists 0 "${file_params}"; then
                # shellcheck source=/dev/null
                . "${file_params}"
            else
                err "Файл параметров '${file_params}' отсутствует! Выполните команду install."
                return 1
            fi
            # заменить переменные соответсвующими значениями переданными через аргументы командной строки, если они есть
            # WIREGUARD SERVER IPv4/MASK
            # MTU

            # Нормализировать action для команды client
            local _act="$(echo " ${ACTION_CLIENT} " | sed -En "s/.*( $action ).*/\1/p" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
            case "${_act}" in
                a | add | new)
                    action='add'
                ;;
                d | del | delete)
                    action='del'
                ;;
                l | list)
                    action='list'
                ;;
                c | count)
                    action='count'
                ;;
                default)
                    action=
                ;;
            esac
            # r=$(client_action "${action}" "${client_name}")
            # echo "$r"
            client_action "${action}" "${client_name}"
        ;;
        "prepare")
            wg_prepare_file_config
        ;;
        *)
            err "Неверная команда: ${cmd}"
            show_help
        ;;
    esac

    debug "main END +++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
}

########################
#### Начало скрипта ####
########################

update_pkg=0

main "$@"

exit $?
