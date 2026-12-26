const widgetLocalStorage: LocalStorage = new LocalStorage();

@Entry(widgetLocalStorage)
@Component
struct WidgetCard {
  @LocalStorageProp('count') count: number = 0;
  @LocalStorageProp('item0Id') item0Id: string = '';
  @LocalStorageProp('item0Title') item0Title: string = '';
  @LocalStorageProp('item0Meta') item0Meta: string = '';
  @LocalStorageProp('item1Id') item1Id: string = '';
  @LocalStorageProp('item1Title') item1Title: string = '';
  @LocalStorageProp('item1Meta') item1Meta: string = '';
  @LocalStorageProp('item2Id') item2Id: string = '';
  @LocalStorageProp('item2Title') item2Title: string = '';
  @LocalStorageProp('item2Meta') item2Meta: string = '';
  @LocalStorageProp('appTitle') appTitle: string = 'MD云阅读';
  @LocalStorageProp('newBtn') newBtn: string = '+ 新建';
  @LocalStorageProp('emptyTitle') emptyTitle: string = '暂无最近文档';
  @LocalStorageProp('emptyDesc') emptyDesc: string = '点击打开书架开始阅读';
  @LocalStorageProp('isRtl') isRtl: boolean = false;
  @LocalStorageProp('accentColor') accentColor: string = '#0A59F7';
  @LocalStorageProp('isCompact') isCompact: boolean = false;

  @Builder
  private docRow(docId: string, title: string, meta: string) {
    Row({ space: 6 }) {
      Column({ space: 1 }) {
        Text(title)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(meta)
          .fontSize(10)
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text('›')
        .fontSize(14)
        .fontColor($r('sys.color.font_tertiary'))
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
    .backgroundColor($r('sys.color.comp_background_tertiary'))
    .borderRadius(10)
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {
          docId: docId
        }
      });
    })
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text(this.appTitle)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .layoutWeight(1)
          .maxLines(1)

        Text(this.newBtn)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_on_primary'))
          .backgroundColor(this.accentColor)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(10)
          .onClick(() => {
            postCardAction(this, {
              action: 'router',
              abilityName: 'EntryAbility',
              params: {
                quickAction: 'new_doc'
              }
            });
          })
      }
      .width('100%')

      if (this.count <= 0) {
        Column({ space: 4 }) {
          Text(this.emptyTitle)
            .fontSize(12)
            .fontColor($r('sys.color.font_secondary'))
          Text(this.emptyDesc)
            .fontSize(10)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          postCardAction(this, {
            action: 'router',
            abilityName: 'EntryAbility',
            params: {}
          });
        })
      } else {
        Column({ space: 4 }) {
          if (this.item0Id.length > 0) {
            this.docRow(this.item0Id, this.item0Title, this.item0Meta)
          }
          if (this.item1Id.length > 0) {
            this.docRow(this.item1Id, this.item1Title, this.item1Meta)
          }
          if (!this.isCompact && this.item2Id.length > 0) {
            this.docRow(this.item2Id, this.item2Title, this.item2Meta)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    .direction(this.isRtl ? Direction.Rtl : Direction.Ltr)
    .padding(12)
    .backgroundColor($r('sys.color.comp_background_list_card'))
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {}
      });
    })
  }
}
