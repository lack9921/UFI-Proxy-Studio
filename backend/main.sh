#!/system/bin/sh
CLASH_CONFIG=/data/clash/Proxy/config.yaml
MIDIR=/data/clash
TOOLSDIR=/data/clash/Scripts

. "$TOOLSDIR"/vi_yaml.sh
. "$TOOLSDIR"/mosdns.sh

getconfig() {
    . "$TOOLSDIR"/ck_cfg.sh
    ckcfg
    [ -z "$subconverter_url" ] && subconverter_url="https://api.taxicab.cc/sub"
    dlyaml
    [ -z "$mode" ] && mode=tproxy
    [ -z "$tproxy_port" ] && tproxy_port=7893
    [ -z "$dns_port" ] && dns_port=1053
    [ -z "$mixed_port" ] && mixed_port=7890
    [ -z "$tun_device" ] && tun_device="tun0"
    [ -z "$fakeip_range" ] && fakeip_range="198.18.0.0/16"
    [ -z "$dashboard" ] && dashboard="zashboard"
    [ -z "$dashboard_url" ] && dashboard_url="https://github.com/Zephyruso/zashboard/releases/latest/download/dist.zip"
    [ -z "$mosdns_enable" ] && mosdns_enable="false"
    dashboard_port=7788
}

dlyaml() {
    if [ "$stop_status" = "true" ] || [ "$read_only" = "fast" ]; then
        return 1
    fi
    first_line=$(head -n '1' "$CLASH_CONFIG")
    case "$first_line" in
    http://*|https://*)
        TEMPLATE_CONFIG="/data/clash/Tools/template.yaml"
        second_line=$(sed -n '2p' "$CLASH_CONFIG")
        if [ -z "$second_line" ]; then
            # echo "第一行是 URL 且没有第二行"
            echo "侦测到clash订阅链接, 正在下载中..."
            url=$(cat ${CLASH_CONFIG})
            /data/data/com.minikano.f50_sms/files/curl -A "clash.meta/v1.19.16" -o "$CLASH_CONFIG" "$url"
            if [ $? -eq 0 ]; then
                echo "订阅导入完成, 继续启动..."
                read_only="false"
            fi
        elif [ "$second_line" = "subconverter" ]; then
            echo "正在准备subconverter..."
            subconverter
        elif [ "$($yq_path e '.proxy-providers | keys | .[]' "$TEMPLATE_CONFIG" |head -n 1)" = "$(echo "$second_line" |cut -d ' ' -f 1)" ] && [ $? -eq 0 ]; then
            echo "正在准备proxy-providers..."
            provider
        fi
    ;;
    Base64|vmess|proxies*)
        TEMPLATE_CONFIG="/data/clash/Tools/normal.yaml"
        echo "正在准备inline..."
        provider_inline
    ;;
    esac
}

ckyaml() {
    mosdns_init
    ckdns_null
    yaml_remove_warning
    test_yaml
    if [ "$read_only" = "true" ]; then
        echo "可能无法启动的配置, 插件暂停启动..."
        exit 1
    elif [ "$read_only" = "fast" ]; then
        echo "可以使用的配置, 插件快速启动..."
        return 0
    fi
    # 预先清理(准备覆盖原有配置)
    list=".redir-port .tproxy-port .dns.listen .tun .external-controller .external-ui .external-ui-url .secret .allow-lan .dns.fake-ip-filter .rule-providers.fakeip-filter .keep-alive-interval .keep-alive-idle .geodata-mode .find-process-mode .mixed-port .port .socks-port .ntp"
    for i in $list;
    do
    delect_key "$i" "$CLASH_CONFIG" >/dev/null 2>&1;
    done
    # 检查fakeip
    fakeip_status=$(check ".dns.enhanced-mode" "$CLASH_CONFIG" "fake-ip")
    if [ "$fakeip_status" = "fake-ip" ]; then
        dns_mode="fake-ip"
    else
        dns_mode="redir-host"
    fi
    echo "检查到 ${dns_mode} 模式"
    if [ "$dns_mode" = "fake-ip" ]; then
    fakeip_range_status=$(check_null ".dns.fake-ip-range" "$CLASH_CONFIG")
        if [ "$fakeip_range_status" = "null" ]; then
            add ".dns.fake-ip-range" "$CLASH_CONFIG" "$fakeip_range" "url"
        elif [ "$fakeip_range_status" != "$fakeip_range" ]; then
            modify ".dns.fake-ip-range" "$CLASH_CONFIG" "$fakeip_range" "url"
        fi
    # 强制启用fake-ip-filter
    $yq_path eval '.dns["fake-ip-filter"] = ["rule-set:fakeip-filter"] |.dns["fake-ip-filter"] style="flow"' -i "$CLASH_CONFIG"
    add ".rule-providers.fakeip-filter.type" "$CLASH_CONFIG" "http" "url"
    add ".rule-providers.fakeip-filter.behavior" "$CLASH_CONFIG" "domain" "url"
    add ".rule-providers.fakeip-filter.format" "$CLASH_CONFIG" "mrs" "url"
    add ".rule-providers.fakeip-filter.path" "$CLASH_CONFIG" "./rule_providers/fake-ip-filter.mrs" "url"
    add ".rule-providers.fakeip-filter.url" "$CLASH_CONFIG" "https://cdn.jsdelivr.net/gh/DustinWin/ruleset_geodata@mihomo-ruleset/fakeip-filter.mrs" "style-url"
    fi
    # 检查是否启用tun模式
    if [ "$mode" = "tun" ]; then
        tun_mode=" device: $tun_device, auto-route: true, auto-detect-interface: true"
        dns_mode=' dns-hijack: ["any:53","tcp://any:53"]'
        tun="tun: {enable: true, stack: mixed,$tun_mode,$dns_mode}"
        cat >>"$CLASH_CONFIG" <<EOF
$tun
EOF
    else
        # TPROXY
        add ".tproxy-port" "$CLASH_CONFIG" "$tproxy_port"
        add ".dns.listen" "$CLASH_CONFIG" "0.0.0.0:$dns_port" "url"
    fi
    # 启用控制面板
    add ".external-controller" "$CLASH_CONFIG" "0.0.0.0:7788" "url"
    add ".secret" "$CLASH_CONFIG" "123456" "style-url"
    add ".external-ui" "$CLASH_CONFIG" "WebUI/$dashboard" "url"
    add ".external-ui-url" "$CLASH_CONFIG" "$dashboard_url" "style-url"
    add ".allow-lan" "$CLASH_CONFIG" "true"

    add ".mixed-port" "$CLASH_CONFIG" "$mixed_port"
    add ".keep-alive-interval" "$CLASH_CONFIG" "15"
    add ".keep-alive-idle" "$CLASH_CONFIG" "600"
    add ".geodata-mode" "$CLASH_CONFIG" "true"
    add ".find-process-mode" "$CLASH_CONFIG" "off" "style-url"

    # 强制启用ntp
    add ".ntp.enable" "$CLASH_CONFIG" "true"
    add ".ntp.write-to-system" "$CLASH_CONFIG" "true"
    add ".ntp.server" "$CLASH_CONFIG" "time.apple.com" "url"
    add ".ntp.port" "$CLASH_CONFIG" "123"
    add ".ntp.interval" "$CLASH_CONFIG" "30"
    yaml_remove_warning

    sha256sum $CLASH_CONFIG |awk '{print $1}' > $TOOLSDIR/fast_sha256
}

yaml_remove_warning() {
    if grep -q '!!merge' $CLASH_CONFIG; then
    sed -i 's/!!merge //g' $CLASH_CONFIG
    fi
}

start() {
    chown root:net_raw $MIDIR/Proxy/Clash.Core 2>/dev/null
    chown root:net_raw $MIDIR/Tools/mosdns_arm64 2>/dev/null
    getconfig
    if ! (ps -ef | grep -- 'Clash.Core -d' | grep -vE 'inotifyd|grep') > /dev/null ; then
        ckyaml
        if [ "$mode" = "tun" ]; then
            TUN_DEVICE=$tun_device
            iptables -I FORWARD -i $TUN_DEVICE -j ACCEPT 2>/dev/null
            iptables -I FORWARD -o $TUN_DEVICE  -j ACCEPT 2>/dev/null
            echo "Clash内核已启动,目标TUN设备:$TUN_DEVICE"
        elif [ "$mode" = "tproxy" ]; then
            # TPROXY
            ap="br0"
            TPROXY_PORT=$tproxy_port
            DNS_PORT=$dns_port
            FAKEIP_RANGE=$fakeip_range
            intranet=(0.0.0.0/8 10.0.0.0/8 100.0.0.0/8 127.0.0.0/8 169.254.0.0/16 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24 192.168.0.0/16 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4 255.255.255.255/32)
            ip rule add fwmark 1 lookup 100
            ip route add local 0.0.0.0/0 dev lo table 100
            # 局域网代理
            iptables -t mangle -N CLASH
            iptables -t mangle -N CLASH_LOCAL
            iptables -t mangle -A CLASH -p tcp --dport 53 -j RETURN
            iptables -t mangle -A CLASH -p udp --dport 53 -j RETURN
            iptables -t mangle -A CLASH -p udp --dport 123 -j RETURN
            for subnet in ${intranet[@]} ; do
                iptables -t mangle -A CLASH -d $subnet -j RETURN
                iptables -t mangle -A CLASH_LOCAL -d $subnet -j RETURN
            done
            iptables -t mangle -N LOCAL_IP_V4
            ip -4 a | awk '/inet/ {print $2}' | grep -vE "^127.0.0.1" | while read -r local_ipv4 ; do
            iptables -w 100 -t mangle -A LOCAL_IP_V4 -d $local_ipv4 -j RETURN
            done
            iptables -t mangle -A CLASH -j LOCAL_IP_V4
            iptables -t mangle -A CLASH -d $FAKEIP_RANGE -j MARK --set-mark 1
            iptables -t mangle -A CLASH -p tcp -j MARK --set-mark 1
            iptables -t mangle -A CLASH -p udp -j MARK --set-mark 1
            iptables -t mangle -A CLASH -p tcp -m mark --mark 1 -j TPROXY --on-port $TPROXY_PORT --tproxy-mark 1
            iptables -t mangle -A CLASH -p udp -m mark --mark 1 -j TPROXY --on-port $TPROXY_PORT --tproxy-mark 1
            iptables -t mangle -I PREROUTING -j CLASH
            # 本机代理 (无法实现)
            iptables -t mangle -A CLASH_LOCAL -m owner --uid-owner root --gid-owner net_raw -j RETURN
            iptables -t mangle -A CLASH_LOCAL -p tcp --dport 53 -j RETURN
            iptables -t mangle -A CLASH_LOCAL -p udp --dport 53 -j RETURN
            iptables -t mangle -A CLASH_LOCAL -j LOCAL_IP_V4
#             iptables -t mangle -A CLASH_LOCAL -m mark --mark 2 -j RETURN
#             iptables -t mangle -A CLASH_LOCAL -p tcp -j MARK --set-mark 1
#             iptables -t mangle -A CLASH_LOCAL -p udp -j MARK --set-mark 1
            iptables -t mangle -I OUTPUT -j CLASH_LOCAL
            iptables -A OUTPUT -d 127.0.0.1 -p tcp -m owner --uid-owner root --gid-owner net_raw -m tcp --dport $TPROXY_PORT -j REJECT
            # DNS转发
            iptables -t nat -N CLASH_DNS
            iptables -t nat -A CLASH_DNS -i lo -j RETURN
            iptables -t nat -A CLASH_DNS -p udp --dport 123 -j REDIRECT --to-ports 123
            iptables -t nat -A CLASH_DNS -p tcp --dport 53 -j REDIRECT --to-ports $DNS_PORT
            iptables -t nat -A CLASH_DNS -p udp --dport 53 -j REDIRECT --to-ports $DNS_PORT
            iptables -t nat -I PREROUTING -j CLASH_DNS

            # 屏蔽QUIC及屏蔽外网访问
            iptables -I INPUT -p udp --dport 443 -j REJECT
            ip6tables -I INPUT -p udp --dport 443 -j REJECT

            ip6tables -t filter -N CLASH_wan6_input
            ip6tables -t filter -A CLASH_wan6_input -p udp -m multiport --dport "$TPROXY_PORT,$DNS_PORT,$mixed_port,$dashboard_port" -j REJECT 2>/dev/null
            ip6tables -t filter -A CLASH_wan6_input -p tcp -m multiport --dport "$TPROXY_PORT,$DNS_PORT,$mixed_port,$dashboard_port" -j REJECT 2>/dev/null
            ip6tables -t filter -I INPUT -j CLASH_wan6_input 2>/dev/null

            # IPv6 透明代理接管 (仅接管热点 br0 下级设备，防止原生 IPv6 泄漏)
            ip -6 rule add fwmark 1 lookup 106 2>/dev/null || true
            ip -6 route add local ::/0 dev lo table 106 2>/dev/null || true
            ip6tables -t mangle -N CLASH_V6
            ip6tables -t mangle -N LOCAL_IP_V6
            ip6tables -t mangle -A CLASH_V6 ! -i "$ap" -j RETURN
            ip6tables -t mangle -A CLASH_V6 -p udp --dport 123 -j RETURN
            ip6tables -t mangle -A CLASH_V6 -p tcp --dport 53 -j RETURN
            ip6tables -t mangle -A CLASH_V6 -p udp --dport 53 -j RETURN
            for subnet6 in ::1/128 ::/128 ::ffff:0:0/96 fe80::/10 fc00::/7 ff00::/8 fec0::/10 2001:db8::/32 ; do
                ip6tables -t mangle -A CLASH_V6 -d "$subnet6" -j RETURN
            done
            ip -6 a | awk '/inet6/ {print $2}' | grep -vE "^::1/" | while read -r local_ipv6 ; do
                ip6tables -w 100 -t mangle -A LOCAL_IP_V6 -d "$local_ipv6" -j RETURN 2>/dev/null
            done
            ip6tables -t mangle -A CLASH_V6 -j LOCAL_IP_V6
            ip6tables -t mangle -A CLASH_V6 -p tcp -j MARK --set-mark 1
            ip6tables -t mangle -A CLASH_V6 -p udp -j MARK --set-mark 1
            ip6tables -t mangle -A CLASH_V6 -p tcp -m mark --mark 1 -j TPROXY --on-port "$TPROXY_PORT" --tproxy-mark 1
            ip6tables -t mangle -A CLASH_V6 -p udp -m mark --mark 1 -j TPROXY --on-port "$TPROXY_PORT" --tproxy-mark 1
            ip6tables -t mangle -I PREROUTING -j CLASH_V6
            ip6tables -A OUTPUT -d ::1 -p tcp -m owner --uid-owner root --gid-owner net_raw -m tcp --dport "$TPROXY_PORT" -j REJECT 2>/dev/null

            # 拒绝下级设备 IPv6 53 端口，强制统一走 IPv4 DNS -> Mihomo 1053 Fake-IP
            ip6tables -t filter -N CLASH_V6_DNS
            ip6tables -t filter -A CLASH_V6_DNS -i "$ap" -p udp --dport 53 -j REJECT
            ip6tables -t filter -A CLASH_V6_DNS -i "$ap" -p tcp --dport 53 -j REJECT
            ip6tables -t filter -I INPUT -j CLASH_V6_DNS 2>/dev/null
            ip6tables -t filter -I FORWARD -j CLASH_V6_DNS 2>/dev/null
            # DNS本机劫持(无法实现)
#             iptables -t nat -N CLASH_DNS_LOCAL
#             iptables -t nat -A CLASH_DNS_LOCAL -m owner --uid-owner root --gid-owner net_raw -j RETURN
#             iptables -t nat -A CLASH_DNS_LOCAL -p tcp --dport 53 -j REDIRECT --to-ports $DNS_PORT
#             iptables -t nat -A CLASH_DNS_LOCAL -p udp --dport 53 -j REDIRECT --to-ports $DNS_PORT
#             iptables -t nat -I OUTPUT -j CLASH_DNS_LOCAL
#             iptables -w 100 -t nat -A OUTPUT -d $FAKEIP_RANGE -p icmp -j DNAT --to-destination 127.0.0.1
#             iptables -w 100 -t nat -A PREROUTING -d $FAKEIP_RANGE -p icmp -j DNAT --to-destination 127.0.0.1
        fi
        GOMEMLIMIT=96MiB GOGC=50 nohup $MIDIR/Proxy/Clash.Core -d $Module_dir/Proxy -f $Module_dir/Proxy/config.yaml > $sdcard_dir/Clash内核日志.txt 2>&1 &
        PID=$!
        renice -n -5 $PID 2>/dev/null || true
        echo -500 > /proc/$PID/oom_score_adj 2>/dev/null || true
        timeout=5
        count=0
        while kill -0 $PID 2>/dev/null; do
        if [ $count -ge $timeout ]; then
            echo "Clash内核已启动,运行模式: $mode"
            break
        fi
        sleep 1
        count=$((count+1))
        done
        if ! kill -0 $PID 2>/dev/null; then
            echo "Clash内核异常停止,请核查配置文件..."
            read_only="true"
            stop
        fi
    else
        echo "Clash内核正在运行中，不执行启动命令"
    fi
}

stop() {
    stop_status="true"
    getconfig
    TUN_DEVICE=$tun_device
    TPROXY_PORT=$tproxy_port
    DNS_PORT=$dns_port
    FAKEIP_RANGE=$fakeip_range
    if (ps -ef | grep -- 'Clash.Core -d' | grep -vE 'inotifyd|grep') > /dev/null ; then
        pid=$(pgrep -f 'Clash.Core -d')
        kill -15 $pid
        echo "Clash内核已关闭并正在清除iptables规则"
    elif [ "$read_only" = "true" ]; then
        echo "正在清理iptables..."
    else
        echo "Clash内核未在运行，不执行停止命令"
    fi
        iptables -D FORWARD -i $TUN_DEVICE -j ACCEPT 2>/dev/null
        iptables -D FORWARD -o $TUN_DEVICE  -j ACCEPT 2>/dev/null
        iptables -t mangle -D PREROUTING -j CLASH 2>/dev/null
        iptables -t mangle -D OUTPUT -j CLASH_LOCAL 2>/dev/null

        iptables -t mangle -F CLASH 2>/dev/null
        iptables -t mangle -X CLASH 2>/dev/null

        iptables -t mangle -F CLASH_LOCAL 2>/dev/null
        iptables -t mangle -X CLASH_LOCAL 2>/dev/null
        iptables -D OUTPUT -d 127.0.0.1 -p tcp -m owner --uid-owner root --gid-owner net_raw -m tcp --dport $TPROXY_PORT -j REJECT 2>/dev/null

        iptables -t mangle -F LOCAL_IP_V4 2>/dev/null
        iptables -t mangle -X LOCAL_IP_V4 2>/dev/null

        iptables -t nat -D PREROUTING -j CLASH_DNS 2>/dev/null
        iptables -t nat -D OUTPUT -j CLASH_DNS_LOCAL 2>/dev/null
        iptables -t nat -F CLASH_DNS 2>/dev/null
        iptables -t nat -X CLASH_DNS 2>/dev/null
        iptables -t nat -F CLASH_DNS_LOCAL 2>/dev/null
        iptables -t nat -X CLASH_DNS_LOCAL 2>/dev/null
        iptables -t nat -D OUTPUT -d $FAKEIP_RANGE -p icmp -j DNAT --to-destination 127.0.0.1 2>/dev/null
        iptables -t nat -D PREROUTING -d $FAKEIP_RANGE -p icmp -j DNAT --to-destination 127.0.0.1 2>/dev/null
        ip rule del fwmark 1 lookup 100 2>/dev/null
        ip route del local 0.0.0.0/0 dev lo table 100 2>/dev/null
        #iptables -D INPUT -p udp --sport 123 -j ACCEPT 2>/dev/null
        iptables -D INPUT -p udp --dport 443 -j REJECT 2>/dev/null
        ip6tables -D INPUT -p udp --dport 443 -j REJECT 2>/dev/null
        mosdns_stop

        ip6tables -t filter -D INPUT -j CLASH_wan6_input 2>/dev/null
        ip6tables -t filter -F CLASH_wan6_input 2>/dev/null
        ip6tables -t filter -X CLASH_wan6_input 2>/dev/null

        ip6tables -t filter -D INPUT -j CLASH_V6_DNS 2>/dev/null
        ip6tables -t filter -D FORWARD -j CLASH_V6_DNS 2>/dev/null
        ip6tables -t filter -F CLASH_V6_DNS 2>/dev/null
        ip6tables -t filter -X CLASH_V6_DNS 2>/dev/null

        ip6tables -t mangle -D PREROUTING -j CLASH_V6 2>/dev/null
        ip6tables -t mangle -F CLASH_V6 2>/dev/null
        ip6tables -t mangle -X CLASH_V6 2>/dev/null
        ip6tables -t mangle -F LOCAL_IP_V6 2>/dev/null
        ip6tables -t mangle -X LOCAL_IP_V6 2>/dev/null
        ip6tables -D OUTPUT -d ::1 -p tcp -m owner --uid-owner root --gid-owner net_raw -m tcp --dport "$TPROXY_PORT" -j REJECT 2>/dev/null
        ip -6 rule del fwmark 1 lookup 106 2>/dev/null || true
        ip -6 route del local ::/0 dev lo table 106 2>/dev/null || true
        return 0
}
