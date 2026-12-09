obj-m += smoke_oot.o

all:
	$(MAKE) -C $(KERNEL_BUILD) M=$(CURDIR) modules

install:
	$(MAKE) -C $(KERNEL_BUILD) M=$(CURDIR) INSTALL_MOD_PATH=$(DESTDIR) modules_install
