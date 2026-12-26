include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-nikki-concord
PKG_VERSION:=0.1.0
PKG_RELEASE:=54
PKG_LICENSE:=GPL-3.0-only
PKG_BUILD_DEPENDS:=luci-base/host

include $(INCLUDE_DIR)/package.mk

# build-root hashes the already stripped executable. Never strip it a second time.
RSTRIP:=:

define Package/luci-app-nikki-concord
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Nikki Concord for PT1570-H10-CT
  DEPENDS:=@TARGET_taurus_generic @aarch64 @USE_MUSL @USE_APK \
	+luci-base +rpcd-mod-ucode +ucode-mod-uci +ucode-mod-fs +ucode-mod-ubus \
	+ca-bundle +curl +yq +busybox +ip-full +jsonfilter +firewall4 +nftables-json \
	+kmod-inet-diag +kmod-nft-socket +kmod-nft-tproxy +kmod-tun +kmod-dummy \
	+libstdcpp +libatomic +libgcc
endef

define Package/luci-app-nikki-concord/conffiles
/etc/config/nikkic
/etc/nikkic/mixin.yaml
/etc/nikkic/profiles/default.yaml
endef

define Build/Prepare
	bash ./sources.sh $(TOPDIR)/.pt-src $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
	bash ./build.sh $(PKG_BUILD_DIR) $(TOOLCHAIN_DIR) $(TARGET_CROSS)
endef

define Package/luci-app-nikki-concord/install
	$(CP) $(PKG_BUILD_DIR)/root/. $(1)/
endef

define Package/luci-app-nikki-concord/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	[ ! -x /etc/init.d/ucitrack ] || /etc/init.d/ucitrack reload || exit 1
	/etc/init.d/rpcd reload || exit 1
}
endef

define Package/luci-app-nikki-concord/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	NIKKIC_REMOVE_FIREWALL=1 /etc/nikkic/scripts/firewall-register.sh || exit 1
	/etc/nikkic/scripts/cn-bypass.sh schedule off >/dev/null || exit 1
}
endef

$(eval $(call BuildPackage,luci-app-nikki-concord))
