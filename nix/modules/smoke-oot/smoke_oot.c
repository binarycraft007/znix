#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/module.h>

MODULE_LICENSE("GPL");
MODULE_AUTHOR("znix");
MODULE_DESCRIPTION("Smoke out-of-tree kernel module");

static int __init smoke_oot_init(void)
{
	pr_info("smoke_oot: loaded\n");
	return 0;
}

static void __exit smoke_oot_exit(void)
{
	pr_info("smoke_oot: unloaded\n");
}

module_init(smoke_oot_init);
module_exit(smoke_oot_exit);
