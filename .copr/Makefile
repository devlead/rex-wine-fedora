# COPR "make srpm" hook: https://docs.pagure.org/copr.copr/user_documentation.html#make-srpm
srpm:
	dnf -y install git rpm-build
	git config --global --add safe.directory '*'
	$(MAKE) -C $(dir $(abspath $(lastword $(MAKEFILE_LIST))))/.. srpm outdir="$(outdir)"
